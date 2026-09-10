import Foundation
import CryptoKit

/// Reads the local, already-authenticated Claude Code state — the account
/// identity from `<profile>/.claude.json` and the OAuth token from the
/// macOS Keychain — for a given `AccountProfile`. Read-only: never writes to
/// either location.
///
/// A non-default profile (`configDir != nil`, set up by the user via
/// `CLAUDE_CONFIG_DIR=<dir> claude` in Terminal) does **not** move
/// credentials to a file, despite what some third-party docs about
/// `CLAUDE_CONFIG_DIR` claim — confirmed empirically on this exact setup.
/// The `claude` CLI still uses the Keychain, just under a different service
/// name: `"Claude Code-credentials-<hash>"`, where `<hash>` is the first 8
/// hex characters of SHA-256 of the profile directory's **absolute** path
/// (no trailing slash). Reverse-engineered by creating a real test profile
/// and matching its Keychain item name against candidate hashes of the
/// path — CRC32/MD5/SHA1 didn't match, SHA-256 did, on the first try with
/// the plain absolute path (not `~`-prefixed, not tilde-expanded some other
/// way, no trailing slash).
enum CredentialsStore {
    private static let defaultKeychainService = "Claude Code-credentials"

    static func readAccount(for profile: AccountProfile) -> ClaudeAccount? {
        guard let data = FileManager.default.contents(atPath: claudeJSONPath(for: profile)) else { return nil }
        return try? JSONDecoder().decode(ClaudeDotJSON.self, from: data).oauthAccount
    }

    static func readOAuthCredentials(for profile: AccountProfile) -> OAuthCredentials? {
        guard let jsonData = readKeychainItem(service: keychainServiceName(for: profile)) else { return nil }
        return try? JSONDecoder().decode(CredentialsFile.self, from: jsonData).claudeAiOauth
    }

    static func claudeJSONPath(for profile: AccountProfile) -> String {
        guard let configDir = profile.configDir, !configDir.isEmpty else {
            return (NSHomeDirectory() as NSString).appendingPathComponent(".claude.json")
        }
        return (configDir as NSString).appendingPathComponent(".claude.json")
    }

    /// The directory holding everything *except* `.claude.json` — `plugins/`,
    /// `settings.json`, `skills/`, `agents/`, `rules/`, and more. `~/.claude`
    /// for the default profile (the same asymmetry `claudeJSONPath` handles:
    /// `.claude.json` sits in the home directory directly, not inside
    /// `~/.claude/`), or the profile's own `configDir` otherwise.
    static func configRootDir(for profile: AccountProfile) -> String {
        guard let configDir = profile.configDir, !configDir.isEmpty else {
            return (NSHomeDirectory() as NSString).appendingPathComponent(".claude")
        }
        return configDir
    }

    /// `~/.claude-profiles/<slug>/projects` for a custom profile,
    /// `~/.claude/projects` for the default one — the directory
    /// `JSONLScanner` walks for local analytics.
    static func projectsDir(for profile: AccountProfile) -> String {
        guard let configDir = profile.configDir, !configDir.isEmpty else {
            return (NSHomeDirectory() as NSString).appendingPathComponent(".claude/projects")
        }
        return (configDir as NSString).appendingPathComponent("projects")
    }

    static func keychainServiceName(for profile: AccountProfile) -> String {
        guard let configDir = profile.configDir, !configDir.isEmpty else { return defaultKeychainService }
        let absolute = (configDir as NSString).standardizingPath
        let digest = SHA256.hash(data: Data(absolute.utf8))
        let hex = digest.compactMap { String(format: "%02x", $0) }.joined()
        return "\(defaultKeychainService)-\(hex.prefix(8))"
    }

    /// Shells out to the built-in `security(1)` tool rather than linking a
    /// Keychain framework — keeps the dependency graph at zero.
    private static func readKeychainItem(service: String) -> Data? {
        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/usr/bin/security")
        task.arguments = ["find-generic-password", "-s", service, "-w"]
        let outPipe = Pipe()
        task.standardOutput = outPipe
        task.standardError = Pipe()
        do {
            try task.run()
            task.waitUntilExit()
            guard task.terminationStatus == 0 else { return nil }
            let raw = outPipe.fileHandleForReading.readDataToEndOfFile()
            guard let jsonString = String(data: raw, encoding: .utf8)?
                .trimmingCharacters(in: .whitespacesAndNewlines)
            else { return nil }
            return jsonString.data(using: .utf8)
        } catch {
            return nil
        }
    }
}
