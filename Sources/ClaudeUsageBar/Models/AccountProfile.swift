import Foundation

/// An isolated Claude Code login — either the default (`configDir == nil`,
/// meaning "no `CLAUDE_CONFIG_DIR`", read from `~/.claude`/the default
/// Keychain item) or a custom one the user set up via
/// `CLAUDE_CONFIG_DIR=<configDir> claude` in Terminal.
///
/// `id` is stable across renames so the "active profile" selection and any
/// stored reference survive the user editing a nickname later.
struct AccountProfile: Codable, Equatable, Identifiable {
    let id: UUID
    var name: String
    /// Absolute path, or `nil` for the default (no env var) profile.
    var configDir: String?

    init(id: UUID = UUID(), name: String, configDir: String?) {
        self.id = id
        self.name = name
        self.configDir = configDir
    }

    static let `default` = AccountProfile(id: UUID(uuidString: "00000000-0000-0000-0000-000000000000")!, name: "", configDir: nil)
    var isDefault: Bool { configDir == nil }

    /// Folds accents, lowercases, and collapses every run of
    /// non-alphanumeric characters into a single `-`, so "João's Work!"
    /// becomes "joao-s-work" — used both for the profile's `configDir`
    /// folder name and its `claude-<slug>` shell alias, so the two always
    /// agree without either one storing a copy of the other.
    static func slug(from nickname: String) -> String {
        let folded = nickname.folding(options: .diacriticInsensitive, locale: .current).lowercased()
        var result = ""
        var lastWasDash = false
        for scalar in folded.unicodeScalars {
            if CharacterSet.alphanumerics.contains(scalar) {
                result.unicodeScalars.append(scalar)
                lastWasDash = false
            } else if !lastWasDash {
                result.append("-")
                lastWasDash = true
            }
        }
        let trimmed = result.trimmingCharacters(in: CharacterSet(charactersIn: "-"))
        return trimmed.isEmpty ? "conta" : trimmed
    }
}
