import AppKit

/// Owns the `NSStatusItem`, drives the 60s refresh timer, and wires fetched
/// state into `MenuBarIcon` / `UsageMenuBuilder`. The only type in the app
/// that mutates UI state.
@MainActor
final class StatusBarController: NSObject {
    private let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private var timer: Timer?
    private var userAgent = AnthropicUsageAPI.fallbackUserAgent
    private var isRefreshing = false
    /// Set when `refresh()` is asked to run again while already in flight
    /// (e.g. a profile switch racing the 60s timer or the startup fetch).
    /// Without this, that second call's early-return would silently drop
    /// the request — the switch would register (`activeProfile` changes),
    /// but nothing would actually re-fetch for the new profile until the
    /// *next* timer tick, up to 60s later. This makes it re-run once the
    /// in-flight call finishes instead of vanishing.
    private var refreshPending = false

    /// `"<scope>:<threshold>"` keys already notified for the current
    /// crossing — see `AlertEvaluator`. Lives here, not in a dedicated
    /// class, for the same reason `isRefreshing` does: it's refresh-cycle
    /// state, and `StatusBarController` is the one place allowed to mutate.
    private var armedAlerts = Set<String>()

    /// Which login `refresh()` reads. Restored from `ProfileStore` at
    /// launch, changed via the "Accounts" submenu or by adding a new one.
    private var activeProfile = ProfileStore.activeProfile

    /// Last rendered state, kept around so switching languages can redraw
    /// the menu instantly without a network round trip.
    private var currentIcon: NSImage?
    private var currentTitle = " …"
    private var currentContent = MenuContent(loading: true)

    override init() {
        super.init()
        statusItem.button?.font = NSFont.monospacedDigitSystemFont(ofSize: NSFont.smallSystemFontSize, weight: .regular)
        statusItem.button?.imagePosition = .imageLeading
        currentIcon = MenuBarIcon.loading()
        applyRender()
        ShellIntegration.regenerate() // covers profiles added before this existed, too

        Task {
            userAgent = ClaudeCLI.usageEndpointUserAgent(fallback: AnthropicUsageAPI.fallbackUserAgent)
            await refresh()
        }
        timer = Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { [weak self] _ in
            Task { @MainActor in await self?.refresh() }
        }
    }

    @objc private func refreshNow() {
        Task { await refresh() }
    }

    @objc private func quit() {
        NSApp.terminate(nil)
    }

    @objc private func selectLanguage(_ sender: NSMenuItem) {
        guard let language = sender.representedObject as? AppLanguage, language != AppLanguage.current else { return }
        AppLanguage.current = language
        applyRender()
    }

    @objc private func toggleAlerts() {
        AlertSettings.enabled.toggle()
        applyRender()
    }

    @objc private func toggleHeatmap() {
        HeatmapSettings.enabled.toggle()
        applyRender()
    }

    @objc private func switchProfile(_ sender: NSMenuItem) {
        guard let profile = sender.representedObject as? AccountProfile, profile.id != activeProfile.id else { return }
        activeProfile = profile
        ProfileStore.activeProfile = profile
        // Immediate feedback that the click registered, instead of leaving
        // the previous profile's data on screen until the network round
        // trip finishes — otherwise a switch during a slow fetch can look
        // like nothing happened at all.
        render(icon: MenuBarIcon.loading(), title: " …", content: MenuContent(loading: true, activeProfileID: profile.id))
        Task { await refresh() }
    }

    /// Runs the modal add-account flow (nickname → terminal instructions →
    /// verify), then saves and switches to the new profile on success. The
    /// flow itself never touches `ProfileStore` — this is the one place
    /// that decides a completed flow becomes a persisted, active profile.
    @objc private func addAccount() {
        guard let profile = AccountProfileFlow.addAccount() else { return }
        ProfileStore.add(profile)
        ShellIntegration.regenerate()
        activeProfile = profile
        ProfileStore.activeProfile = profile
        render(icon: MenuBarIcon.loading(), title: " …", content: MenuContent(loading: true, activeProfileID: profile.id))
        Task { await refresh() }
    }

    @objc private func installShellHook() {
        AccountProfileFlow.installShellHookAndReport()
    }

    private func refresh() async {
        guard !isRefreshing else {
            refreshPending = true
            return
        }
        isRefreshing = true
        defer {
            isRefreshing = false
            if refreshPending {
                refreshPending = false
                Task { await refresh() }
            }
        }

        // Runs concurrently with the credential read + network fetch below —
        // it's a local file scan, entirely independent of login state, so
        // it shouldn't add latency on top of the API round trip.
        async let localUsageTask = JSONLScanner.shared.scan(profile: activeProfile)

        let account = CredentialsStore.readAccount(for: activeProfile)

        guard let credentials = CredentialsStore.readOAuthCredentials(for: activeProfile) else {
            render(
                icon: MenuBarIcon.warning(),
                title: " —",
                content: MenuContent(account: account, error: .noKeychainCredentials, localUsage: await localUsageTask, activeProfileID: activeProfile.id)
            )
            return
        }

        let usageResult = await AnthropicUsageAPI.fetchUsage(accessToken: credentials.accessToken, userAgent: userAgent)
        let localUsage = await localUsageTask
        switch usageResult {
        case .success(let usage):
            let fiveHourPct = UsageFormatter.percent(usage.fiveHour?.utilization)
            let sevenDayPct = UsageFormatter.percent(usage.sevenDay?.utilization)
            checkAlerts(sessionPct: fiveHourPct, weeklyPct: sevenDayPct)
            render(
                icon: MenuBarIcon.usageGauge(percent: fiveHourPct),
                title: " \(fiveHourPct)%",
                content: MenuContent(account: account, credentials: credentials, usage: usage, localUsage: localUsage, activeProfileID: activeProfile.id)
            )
        case .failure(.unauthorized):
            render(
                icon: MenuBarIcon.warning(),
                title: " —",
                content: MenuContent(account: account, credentials: credentials, error: .sessionExpired, localUsage: localUsage, activeProfileID: activeProfile.id)
            )
        case .failure:
            render(
                icon: MenuBarIcon.warning(),
                title: " —",
                content: MenuContent(account: account, credentials: credentials, error: .fetchFailed, localUsage: localUsage, activeProfileID: activeProfile.id)
            )
        }
    }

    /// Notifies for any newly-crossed threshold, skipped entirely while
    /// alerts are off — `armedAlerts` is simply left untouched in that case,
    /// so a crossing that happened while muted still notifies once the user
    /// turns alerts back on, but a crossing already notified before muting
    /// doesn't fire again just because it's still above the threshold.
    private func checkAlerts(sessionPct: Int, weeklyPct: Int) {
        guard AlertSettings.enabled else { return }
        let (newArmed, due) = AlertEvaluator.evaluate(armed: armedAlerts, sessionPct: sessionPct, weeklyPct: weeklyPct)
        armedAlerts = newArmed
        for notification in due {
            AlertCenter.notify(
                title: "ClaudeUsageBar",
                body: L10n.alertBody(scope: notification.scope, threshold: notification.threshold, pct: notification.pct)
            )
        }
    }

    private func render(icon: NSImage?, title: String, content: MenuContent) {
        currentIcon = icon
        currentTitle = title
        currentContent = content
        applyRender()
    }

    /// Redraws the status item and menu from the cached state — used both
    /// after a fresh fetch and after a plain language switch.
    private func applyRender() {
        statusItem.button?.image = currentIcon
        statusItem.button?.title = currentTitle
        statusItem.menu = UsageMenuBuilder.build(
            currentContent,
            target: self,
            refreshAction: #selector(refreshNow),
            quitAction: #selector(quit),
            languageAction: #selector(selectLanguage(_:)),
            alertsAction: #selector(toggleAlerts),
            heatmapAction: #selector(toggleHeatmap),
            switchProfileAction: #selector(switchProfile(_:)),
            addAccountAction: #selector(addAccount),
            installShellHookAction: #selector(installShellHook)
        )
    }
}
