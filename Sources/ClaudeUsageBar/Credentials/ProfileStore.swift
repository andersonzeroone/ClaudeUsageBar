import Foundation

/// Persists the custom account profiles the user has added (via the
/// account-switcher UI), plus which one is active. The default profile
/// (`AccountProfile.default`) is never stored — it always exists
/// implicitly, same idea as claude-switch's implicit "personal".
enum ProfileStore {
    private static let profilesKey = "ClaudeUsageBar.profiles"
    private static let activeProfileIDKey = "ClaudeUsageBar.activeProfileID"

    static var customProfiles: [AccountProfile] {
        get {
            guard let data = UserDefaults.standard.data(forKey: profilesKey) else { return [] }
            return (try? JSONDecoder().decode([AccountProfile].self, from: data)) ?? []
        }
        set {
            guard let data = try? JSONEncoder().encode(newValue) else { return }
            UserDefaults.standard.set(data, forKey: profilesKey)
        }
    }

    /// The default profile first, then custom ones in the order they were added.
    static var allProfiles: [AccountProfile] { [.default] + customProfiles }

    static var activeProfile: AccountProfile {
        get {
            guard let idString = UserDefaults.standard.string(forKey: activeProfileIDKey),
                  let id = UUID(uuidString: idString)
            else { return .default }
            return allProfiles.first { $0.id == id } ?? .default
        }
        set { UserDefaults.standard.set(newValue.id.uuidString, forKey: activeProfileIDKey) }
    }

    static func add(_ profile: AccountProfile) {
        customProfiles += [profile]
    }

    /// Removing the active profile falls back to `.default` — there's
    /// always something valid to show, never a dangling selection.
    static func remove(id: UUID) {
        customProfiles.removeAll { $0.id == id }
        if activeProfile.id == id { activeProfile = .default }
    }
}
