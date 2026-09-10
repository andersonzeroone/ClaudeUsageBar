import AppKit

/// Why the last fetch didn't produce usable usage data — kept unlocalized so
/// the menu builder can translate it fresh on every render (including a
/// pure language switch with no new fetch), instead of freezing a message
/// string in whatever language was active when the error happened.
enum UsageErrorReason {
    case noKeychainCredentials
    case sessionExpired
    case fetchFailed

    var localizedMessage: String {
        switch self {
        case .noKeychainCredentials: return L10n.errorNoKeychain
        case .sessionExpired: return L10n.errorSessionExpired
        case .fetchFailed: return L10n.errorFetchFailed
        }
    }
}

/// Everything the dropdown menu needs to render one refresh cycle's worth of
/// state. A plain value type so `UsageMenuBuilder` stays a pure function of
/// its input.
struct MenuContent {
    var loading = false
    var account: ClaudeAccount?
    var credentials: OAuthCredentials?
    var usage: UsageResponse?
    var error: UsageErrorReason?
    var localUsage: LocalUsageSnapshot?
    var activeProfileID = AccountProfile.default.id
}

/// Builds the `NSMenu` shown when the status item is clicked. Pure
/// presentation: it never touches the network or the Keychain itself.
enum UsageMenuBuilder {
    private static let rowWidth: CGFloat = 280
    private static let rowIndent: CGFloat = 14

    static func build(
        _ content: MenuContent,
        target: AnyObject,
        refreshAction: Selector,
        quitAction: Selector,
        languageAction: Selector,
        alertsAction: Selector,
        heatmapAction: Selector,
        switchProfileAction: Selector,
        addAccountAction: Selector,
        installShellHookAction: Selector
    ) -> NSMenu {
        let menu = NSMenu()

        /// Renders as a plain, custom `NSView` row instead of a disabled
        /// `NSMenuItem` title. A disabled item's text gets dimmed by AppKit
        /// itself regardless of any color set on it — the only reliable way
        /// to get an exact color (for the secondary/tertiary hierarchy, or
        /// the severity-colored progress bar) is to draw it ourselves.
        ///
        /// Wraps instead of truncating, and grows the row to fit — long
        /// error messages or organization names would otherwise get cut off
        /// with an ellipsis at a fixed single-line height.
        func addLabel(_ attributed: NSAttributedString, minHeight: CGFloat = 20) {
            let contentWidth = rowWidth - rowIndent * 2
            let textHeight = ceil(attributed.boundingRect(
                with: NSSize(width: contentWidth, height: .greatestFiniteMagnitude),
                options: [.usesLineFragmentOrigin, .usesFontLeading]
            ).height)

            let label = NSTextField(labelWithAttributedString: attributed)
            label.lineBreakMode = .byWordWrapping
            label.maximumNumberOfLines = 0
            label.preferredMaxLayoutWidth = contentWidth

            let height = max(minHeight, textHeight + 6)
            label.frame = NSRect(x: rowIndent, y: (height - textHeight) / 2, width: contentWidth, height: textHeight)
            let container = NSView(frame: NSRect(x: 0, y: 0, width: rowWidth, height: height))
            container.addSubview(label)
            let item = NSMenuItem(title: "", action: nil, keyEquivalent: "")
            item.isEnabled = false
            item.view = container
            menu.addItem(item)
        }

        func addPrimary(_ text: String, bold: Bool = false) {
            addLabel(NSAttributedString(string: text, attributes: [
                .font: bold ? NSFont.boldSystemFont(ofSize: 13) : NSFont.systemFont(ofSize: 13),
                .foregroundColor: NSColor.labelColor,
            ]))
        }

        func addSecondary(_ text: String) {
            addLabel(NSAttributedString(string: text, attributes: [
                .font: NSFont.systemFont(ofSize: 12),
                .foregroundColor: NSColor.secondaryLabelColor,
            ]))
        }

        /// A usage row with a two-tone, severity-colored progress bar.
        func addUsageLine(label: String, pct: Int) {
            let (filled, empty) = UsageFormatter.textBarComponents(pct)
            let barFont = NSFont.monospacedSystemFont(ofSize: 12, weight: .medium)
            let line = NSMutableAttributedString(string: "\(label)  ", attributes: [
                .font: NSFont.systemFont(ofSize: 13),
                .foregroundColor: NSColor.labelColor,
            ])
            line.append(NSAttributedString(string: filled, attributes: [
                .font: barFont,
                .foregroundColor: UsageSeverity.color(for: pct),
            ]))
            line.append(NSAttributedString(string: empty, attributes: [
                .font: barFont,
                .foregroundColor: NSColor.tertiaryLabelColor,
            ]))
            line.append(NSAttributedString(string: "  \(pct)%", attributes: [
                .font: NSFont.systemFont(ofSize: 13, weight: .semibold),
                .foregroundColor: NSColor.labelColor,
            ]))
            addLabel(line, minHeight: 22)
        }

        /// A "Sonnet 5   1.6M tok" row for the by-model breakdown — plain
        /// text, unlike `addUsageLine`, since there's no single 100%-budget
        /// denominator to draw a bar against here.
        func addModelLine(label: String, tokens: Int) {
            let line = NSMutableAttributedString(string: label, attributes: [
                .font: NSFont.systemFont(ofSize: 12),
                .foregroundColor: NSColor.labelColor,
            ])
            line.append(NSAttributedString(string: "  \(UsageFormatter.compactTokens(tokens)) tok", attributes: [
                .font: NSFont.monospacedSystemFont(ofSize: 12, weight: .regular),
                .foregroundColor: NSColor.secondaryLabelColor,
            ]))
            addLabel(line)
        }

        /// Embeds a `HeatmapView` the same way `addLabel` embeds text — a
        /// disabled `NSMenuItem` whose `view` is a custom `NSView`, since
        /// `NSMenu` has no native way to show anything but text/images.
        func addHeatmap(_ days: [Int]) {
            let contentWidth = rowWidth - rowIndent * 2
            let heatmap = HeatmapView(days: days, width: contentWidth)
            let container = NSView(frame: NSRect(x: 0, y: 0, width: rowWidth, height: heatmap.frame.height + 6))
            heatmap.frame.origin = NSPoint(x: rowIndent, y: 3)
            container.addSubview(heatmap)
            let item = NSMenuItem(title: "", action: nil, keyEquivalent: "")
            item.isEnabled = false
            item.view = container
            menu.addItem(item)
        }

        /// "leve ■ ■ ■ ■ ■ pesado" — same four-tier colors `HeatmapView`
        /// paints, plus the empty-gray for a no-usage day, so the grid's
        /// color coding doesn't have to be guessed at.
        func addHeatmapLegend() {
            let textAttrs: [NSAttributedString.Key: Any] = [
                .font: NSFont.systemFont(ofSize: 11),
                .foregroundColor: NSColor.tertiaryLabelColor,
            ]
            let swatchFont = NSFont.monospacedSystemFont(ofSize: 11, weight: .medium)
            let line = NSMutableAttributedString(string: "\(L10n.heatmapLegendLow)  ", attributes: textAttrs)
            let swatchColors = [NSColor.tertiaryLabelColor.withAlphaComponent(0.25)]
                + [25, 60, 80, 95].map { UsageSeverity.color(for: $0) }
            for color in swatchColors {
                line.append(NSAttributedString(string: "■ ", attributes: [.font: swatchFont, .foregroundColor: color]))
            }
            line.append(NSAttributedString(string: " \(L10n.heatmapLegendHigh)", attributes: textAttrs))
            addLabel(line, minHeight: 16)
        }

        if let account = content.account {
            addPrimary(account.displayName ?? L10n.accountFallbackName, bold: true)
            if let email = account.emailAddress { addSecondary(email) }
            if let org = account.organizationName { addSecondary(L10n.org(org)) }
        } else {
            addPrimary(L10n.accountUnknownTitle, bold: true)
            addSecondary(L10n.accountUnknownDetail)
        }
        addSecondary(L10n.plan(content.credentials?.planLabel ?? L10n.planUnknown))
        if let local = content.localUsage, let status = local.status {
            addSecondary(L10n.statusLine(L10n.statusLabel(status)))
        }
        menu.addItem(.separator())

        if content.loading {
            addSecondary(L10n.loadingUsage)
        } else if let error = content.error {
            addPrimary("⚠️ \(error.localizedMessage)")
        } else if let usage = content.usage {
            let fivePct = UsageFormatter.percent(usage.fiveHour?.utilization)
            let sevenPct = UsageFormatter.percent(usage.sevenDay?.utilization)
            addUsageLine(label: L10n.sessionLabel, pct: fivePct)
            addSecondary(L10n.resetsLine(UsageFormatter.resetDescription(usage.fiveHour?.resetsAt)))
            menu.addItem(.separator())
            addUsageLine(label: L10n.weeklyLabel, pct: sevenPct)
            addSecondary(L10n.resetsLine(UsageFormatter.resetDescription(usage.sevenDay?.resetsAt)))
        } else {
            addSecondary(L10n.noUsageData)
        }

        if let local = content.localUsage, !local.byModel.isEmpty || local.monthTokens > 0 {
            menu.addItem(.separator())
            if !local.byModel.isEmpty {
                addSecondary(L10n.byModelTitle)
                for entry in local.byModel {
                    addModelLine(label: entry.label, tokens: entry.tokens)
                }
            }
            addSecondary(L10n.todayMonthLine(
                today: UsageFormatter.compactTokens(local.todayTokens),
                month: UsageFormatter.compactTokens(local.monthTokens)
            ))
            if local.tokensPerMinute > 0 {
                addSecondary(L10n.throughputLine(UsageFormatter.compactTokens(local.tokensPerMinute)))
            }
            if HeatmapSettings.enabled, local.days30.contains(where: { $0 > 0 }) {
                addSecondary(L10n.last30DaysTitle)
                addHeatmap(local.days30)
                addHeatmapLegend()
            }
        }

        menu.addItem(.separator())
        addSecondary(L10n.updatedAt(UsageFormatter.timestampFormat.string(from: Date())))

        let accountsItem = NSMenuItem(title: L10n.accountsMenuTitle, action: nil, keyEquivalent: "")
        let accountsMenu = NSMenu()

        // Flags profiles that are logged in under the *same* Claude
        // account — the usual cause is running a bare `claude` (no
        // CLAUDE_CONFIG_DIR) by habit, which silently overwrites the
        // default profile's login with whatever account you pick, even if
        // that's meant to be a different profile's account. Reading every
        // profile's identity here (not just the active one) is the only
        // way to catch this — it's cheap (a handful of file/Keychain
        // reads at most) since this submenu is rebuilt on every render
        // anyway.
        var profilesByEmail: [String: [AccountProfile]] = [:]
        for profile in ProfileStore.allProfiles {
            guard let email = CredentialsStore.readAccount(for: profile)?.emailAddress else { continue }
            profilesByEmail[email, default: []].append(profile)
        }
        let duplicatedProfileIDs = Set(profilesByEmail.values.filter { $0.count > 1 }.flatMap { $0.map(\.id) })
        if !duplicatedProfileIDs.isEmpty {
            let warning = NSMenuItem(title: L10n.duplicateAccountWarning, action: nil, keyEquivalent: "")
            warning.isEnabled = false
            accountsMenu.addItem(warning)
            accountsMenu.addItem(.separator())
        }

        func accountTitle(_ profile: AccountProfile) -> String {
            let base = profile.isDefault ? L10n.defaultProfileLabel : profile.name
            return duplicatedProfileIDs.contains(profile.id) ? "⚠️ \(base)" : base
        }

        // ⌘1–⌘9 while this submenu is open — not a global hotkey (AppKit
        // menu key equivalents only fire while their menu is showing), but
        // enough to switch without reaching for the mouse once it's open.
        for (index, profile) in ProfileStore.allProfiles.prefix(9).enumerated() {
            let item = NSMenuItem(title: accountTitle(profile), action: switchProfileAction, keyEquivalent: "\(index + 1)")
            item.keyEquivalentModifierMask = [.command]
            item.target = target
            item.representedObject = profile
            item.state = (profile.id == content.activeProfileID) ? .on : .off
            accountsMenu.addItem(item)
        }
        for profile in ProfileStore.allProfiles.dropFirst(9) {
            let item = NSMenuItem(title: accountTitle(profile), action: switchProfileAction, keyEquivalent: "")
            item.target = target
            item.representedObject = profile
            item.state = (profile.id == content.activeProfileID) ? .on : .off
            accountsMenu.addItem(item)
        }
        accountsMenu.addItem(.separator())
        let addAccountItem = NSMenuItem(title: L10n.addAccountTitle, action: addAccountAction, keyEquivalent: "")
        addAccountItem.target = target
        accountsMenu.addItem(addAccountItem)
        let installHookItem = NSMenuItem(title: L10n.installShellHookTitle, action: installShellHookAction, keyEquivalent: "")
        installHookItem.target = target
        accountsMenu.addItem(installHookItem)
        accountsItem.submenu = accountsMenu
        menu.addItem(accountsItem)

        let languageItem = NSMenuItem(title: L10n.languageMenuTitle, action: nil, keyEquivalent: "")
        let languageMenu = NSMenu()
        for language in AppLanguage.allCases {
            let item = NSMenuItem(title: language.displayName, action: languageAction, keyEquivalent: "")
            item.target = target
            item.representedObject = language
            item.state = (language == AppLanguage.current) ? .on : .off
            languageMenu.addItem(item)
        }
        languageItem.submenu = languageMenu
        menu.addItem(languageItem)

        let alertsItem = NSMenuItem(title: L10n.alertsMenuTitle, action: alertsAction, keyEquivalent: "")
        alertsItem.target = target
        alertsItem.state = AlertSettings.enabled ? .on : .off
        menu.addItem(alertsItem)

        let heatmapItem = NSMenuItem(title: L10n.heatmapMenuTitle, action: heatmapAction, keyEquivalent: "")
        heatmapItem.target = target
        heatmapItem.state = HeatmapSettings.enabled ? .on : .off
        menu.addItem(heatmapItem)

        let refreshItem = NSMenuItem(title: L10n.refreshNow, action: refreshAction, keyEquivalent: "r")
        refreshItem.target = target
        menu.addItem(refreshItem)

        menu.addItem(.separator())
        let quitItem = NSMenuItem(title: L10n.quit, action: quitAction, keyEquivalent: "q")
        quitItem.target = target
        menu.addItem(quitItem)

        return menu
    }
}
