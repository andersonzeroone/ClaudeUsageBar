import Foundation

/// The only place allowed to fire a native notification. Shells out to
/// `/usr/bin/osascript` rather than linking `UserNotifications` — same
/// "built-in tool, zero dependencies" pattern as `CredentialsStore`.
///
/// This isn't a style choice: `UNUserNotificationCenter` hard-crashes
/// (`NSInternalInconsistencyException: bundleProxyForCurrentProcess is nil`)
/// when called from a plain executable with no `.app` bundle, which is
/// exactly how this binary ships. The legacy `NSUserNotificationCenter`
/// doesn't crash, but on macOS 11+ its banners are frequently swallowed
/// silently by `usernoted` for the same "no registered bundle" reason.
/// `osascript -e 'display notification'` is the one path that reliably
/// shows a banner from an unbundled binary — the same trick shell scripts
/// and Homebrew-installed CLIs use. First call may prompt for notification
/// permission, attributed to whatever runs `osascript` (usually
/// "Script Editor" or "System Events") — click Allow once, same as the
/// Keychain prompt.
enum AlertCenter {
    static func notify(title: String, body: String) {
        let script = """
        display notification "\(escape(body))" with title "\(escape(title))" sound name "default"
        """
        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        task.arguments = ["-e", script]
        task.standardOutput = Pipe()
        task.standardError = Pipe()
        try? task.run() // fire-and-forget: spawns async, no waitUntilExit
    }

    /// Escapes the two characters that would otherwise break out of the
    /// AppleScript string literal.
    private static func escape(_ s: String) -> String {
        s.replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
    }
}
