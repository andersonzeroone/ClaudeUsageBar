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

    /// `"<scope>:<threshold>"` keys already notified for the current
    /// crossing — see `AlertEvaluator`. Lives here, not in a dedicated
    /// class, for the same reason `isRefreshing` does: it's refresh-cycle
    /// state, and `StatusBarController` is the one place allowed to mutate.
    private var armedAlerts = Set<String>()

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

    private func refresh() async {
        guard !isRefreshing else { return }
        isRefreshing = true
        defer { isRefreshing = false }

        // Runs concurrently with the credential read + network fetch below —
        // it's a local file scan, entirely independent of login state, so
        // it shouldn't add latency on top of the API round trip.
        async let localUsageTask = JSONLScanner.shared.scan()

        let account = CredentialsStore.readAccount()

        guard let credentials = CredentialsStore.readOAuthCredentials() else {
            render(
                icon: MenuBarIcon.warning(),
                title: " —",
                content: MenuContent(account: account, error: .noKeychainCredentials, localUsage: await localUsageTask)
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
                content: MenuContent(account: account, credentials: credentials, usage: usage, localUsage: localUsage)
            )
        case .failure(.unauthorized):
            render(
                icon: MenuBarIcon.warning(),
                title: " —",
                content: MenuContent(account: account, credentials: credentials, error: .sessionExpired, localUsage: localUsage)
            )
        case .failure:
            render(
                icon: MenuBarIcon.warning(),
                title: " —",
                content: MenuContent(account: account, credentials: credentials, error: .fetchFailed, localUsage: localUsage)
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
            heatmapAction: #selector(toggleHeatmap)
        )
    }
}
