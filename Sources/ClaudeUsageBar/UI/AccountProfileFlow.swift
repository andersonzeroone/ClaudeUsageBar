import AppKit

/// The "add a new account profile" flow: ask for a nickname, show the
/// `CLAUDE_CONFIG_DIR=... claude` command to run in Terminal, then verify
/// the login actually landed before handing back a profile to save. Three
/// chained `NSAlert`s — the only multi-step window flow in the app, kept in
/// its own file instead of inline in `StatusBarController`.
///
/// The app never runs the login itself — it only reads what `claude`
/// already wrote, same as the default profile today. This flow's only job
/// is turning a nickname into a `CLAUDE_CONFIG_DIR` path and then checking
/// whether that path has a logged-in account yet.
@MainActor
enum AccountProfileFlow {
    /// Runs `ShellIntegration.installShellHook()` and reports the result in
    /// a single alert — this is the one place in the app where a menu click
    /// leads to editing a file the app doesn't own (`.zshrc`/`.bash_profile`).
    static func installShellHookAndReport() {
        let result = ShellIntegration.installShellHook()
        let alert = NSAlert()
        switch result {
        case .added:
            alert.messageText = L10n.shellHookAddedTitle
            alert.informativeText = L10n.shellHookAddedBody
        case .alreadyPresent:
            alert.messageText = L10n.shellHookAlreadyPresentTitle
            alert.informativeText = L10n.shellHookAlreadyPresentBody
        case .noRCFile:
            alert.messageText = L10n.shellHookNoRCFileTitle
            alert.informativeText = L10n.shellHookNoRCFileBody
        case .writeFailed:
            alert.messageText = L10n.shellHookWriteFailedTitle
            alert.informativeText = L10n.shellHookWriteFailedBody
        }
        alert.addButton(withTitle: L10n.okButton)
        alert.runModal()
    }

    /// Runs the whole flow modally, blocking until the user finishes or
    /// cancels. Returns the new profile on success (not yet saved to
    /// `ProfileStore` — the caller decides that), or `nil` on cancel.
    static func addAccount() -> AccountProfile? {
        guard let nickname = askNickname() else { return nil }
        let configDir = configDirectory(forNickname: nickname)
        let candidate = AccountProfile(name: nickname, configDir: configDir)

        while true {
            switch showInstructions(name: nickname, configDir: configDir) {
            case .cancelled:
                return nil
            case .verify:
                if CredentialsStore.readAccount(for: candidate) != nil {
                    // CLAUDE_CONFIG_DIR isolates everything, not just auth
                    // — a brand-new profile has no plugins, MCP servers, or
                    // skills configured yet. Only ever writes into
                    // `candidate`'s own directory, never `.default`'s.
                    let sync = ProfileSync.syncCustomizations(from: .default, into: candidate)
                    showSyncResult(sync)
                    return candidate
                }
                if !showNotFoundRetry() { return nil }
            }
        }
    }

    private static func askNickname() -> String? {
        let alert = NSAlert()
        alert.messageText = L10n.addAccountNicknameTitle
        alert.informativeText = L10n.addAccountNicknameBody
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 260, height: 24))
        field.placeholderString = L10n.addAccountNicknamePlaceholder
        alert.accessoryView = field
        alert.window.initialFirstResponder = field
        alert.addButton(withTitle: L10n.continueButton)
        alert.addButton(withTitle: L10n.cancelButton)

        // Disabled until there's real text — the placeholder alone
        // (`field.stringValue` is empty while a placeholder shows) would
        // otherwise let a blank nickname through. `NicknameFieldObserver`
        // has to be a real object because `NSTextFieldDelegate` can't be a
        // closure; kept alive by this `let` for the scope of `runModal()`.
        let continueButton = alert.buttons[0]
        continueButton.isEnabled = false
        let observer = NicknameFieldObserver(button: continueButton)
        field.delegate = observer

        guard alert.runModal() == .alertFirstButtonReturn else { return nil }
        let trimmed = field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    private enum InstructionsResult { case verify, cancelled }

    private static func showInstructions(name: String, configDir: String) -> InstructionsResult {
        let command = "CLAUDE_CONFIG_DIR=\(configDir) claude"
        // NSAlert can't run code on a button click without also dismissing
        // the alert, so a real "Copy" button means re-showing the same
        // alert after copying instead of returning — a small loop, not a
        // one-shot modal call.
        while true {
            let alert = NSAlert()
            alert.messageText = L10n.addAccountInstructionsTitle
            alert.informativeText = L10n.addAccountInstructionsBody(name: name)
            let field = NSTextField(labelWithString: command)
            field.isSelectable = true
            field.font = .monospacedSystemFont(ofSize: 12, weight: .regular)
            field.lineBreakMode = .byClipping
            field.frame = NSRect(x: 0, y: 0, width: 420, height: 20)
            alert.accessoryView = field
            // Rightmost = default = the button `.alertFirstButtonReturn`
            // maps to — "Copy" is what the user needs first, so it gets
            // that spot (and the Return-key binding).
            alert.addButton(withTitle: L10n.copyCommandButton)
            alert.addButton(withTitle: L10n.verifyLoginButton)
            alert.addButton(withTitle: L10n.cancelButton)
            switch alert.runModal() {
            case .alertFirstButtonReturn:
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(command, forType: .string)
                continue
            case .alertSecondButtonReturn:
                return .verify
            default:
                return .cancelled
            }
        }
    }

    private static func showNotFoundRetry() -> Bool {
        let alert = NSAlert()
        alert.messageText = L10n.addAccountNotFoundTitle
        alert.informativeText = L10n.addAccountNotFoundBody
        alert.addButton(withTitle: L10n.tryAgainButton)
        alert.addButton(withTitle: L10n.cancelButton)
        return alert.runModal() == .alertFirstButtonReturn
    }

    /// Silent when there's nothing worth mentioning (no plugins configured
    /// on the reference profile at all) — only speaks up when something was
    /// actually copied.
    private static func showSyncResult(_ sync: ProfileSync.Result) {
        guard sync.copiedPlugins || sync.copiedSkillsAgentsRules || !sync.mergedMCPServers.isEmpty else { return }
        let alert = NSAlert()
        alert.messageText = L10n.profileSyncTitle
        alert.informativeText = L10n.profileSyncBody(merged: sync.mergedMCPServers)
        alert.addButton(withTitle: L10n.okButton)
        alert.runModal()
    }

    /// `~/.claude-profiles/<slug>`, de-duplicated against existing custom
    /// profiles' directories (`-2`, `-3`, ...) so two accounts nicknamed
    /// similarly (or identically) never collide on the same folder.
    private static func configDirectory(forNickname nickname: String) -> String {
        let base = AccountProfile.slug(from: nickname)
        let root = (NSHomeDirectory() as NSString).appendingPathComponent(".claude-profiles")
        let existing = Set(ProfileStore.customProfiles.compactMap { $0.configDir.map { ($0 as NSString).lastPathComponent } })
        var candidate = base
        var n = 2
        while existing.contains(candidate) {
            candidate = "\(base)-\(n)"
            n += 1
        }
        return (root as NSString).appendingPathComponent(candidate)
    }

}

/// Enables/disables the nickname alert's "Continue" button as the field's
/// text goes from empty to non-empty and back. `NSTextFieldDelegate` must
/// be a class, not a closure, hence this tiny standalone type.
private final class NicknameFieldObserver: NSObject, NSTextFieldDelegate {
    private let button: NSButton
    init(button: NSButton) { self.button = button }

    func controlTextDidChange(_ obj: Notification) {
        guard let field = obj.object as? NSTextField else { return }
        button.isEnabled = !field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }
}
