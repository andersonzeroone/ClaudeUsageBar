import Foundation

/// Persists the custom account profiles the user has added, plus which one
/// is active — in a shared JSON file (`~/.claude-usagebar/profiles.json`),
/// not `UserDefaults`. `UserDefaults.standard` is isolated per executable
/// name for an unbundled binary like this one, confirmed empirically: a
/// differently-named test binary saw an empty profile list even with real
/// data saved by the app. A companion CLI tool is a *separate* binary, so
/// anything meant to be visible to both has to live in a file both actually
/// read, not a per-process preferences domain.
///
/// The default profile (`AccountProfile.default`) is never stored — it
/// always exists implicitly, same idea as claude-switch's implicit
/// "personal".
enum ProfileStore {
    static var storePath: String {
        (NSHomeDirectory() as NSString).appendingPathComponent(".claude-usagebar/profiles.json")
    }

    private struct StoredState: Codable {
        var profiles: [AccountProfile] = []
        var activeProfileID: UUID?
    }

    private static func load() -> StoredState {
        migrateFromUserDefaultsIfNeeded()
        guard let data = FileManager.default.contents(atPath: storePath),
              let state = try? JSONDecoder().decode(StoredState.self, from: data)
        else { return StoredState() }
        return state
    }

    private static func save(_ state: StoredState) {
        guard let data = try? JSONEncoder().encode(state) else { return }
        let dir = (storePath as NSString).deletingLastPathComponent
        try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
        try? data.write(to: URL(fileURLWithPath: storePath), options: .atomic)
    }

    static var customProfiles: [AccountProfile] {
        get { load().profiles }
        set {
            var state = load()
            state.profiles = newValue
            save(state)
        }
    }

    /// The default profile first, then custom ones in the order they were added.
    static var allProfiles: [AccountProfile] { [.default] + customProfiles }

    static var activeProfile: AccountProfile {
        get {
            guard let id = load().activeProfileID else { return .default }
            return allProfiles.first { $0.id == id } ?? .default
        }
        set {
            var state = load()
            state.activeProfileID = newValue.id
            save(state)
        }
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

    /// One-time import from the old `UserDefaults`-backed store, so
    /// profiles added before this file-based version shipped aren't lost.
    /// Only runs while the new file doesn't exist yet and there's actually
    /// something to bring over — once the file exists, it's the sole
    /// source of truth and this never runs again.
    private static func migrateFromUserDefaultsIfNeeded() {
        guard !FileManager.default.fileExists(atPath: storePath) else { return }
        guard let data = UserDefaults.standard.data(forKey: "ClaudeUsageBar.profiles"),
              let oldProfiles = try? JSONDecoder().decode([AccountProfile].self, from: data),
              !oldProfiles.isEmpty
        else { return }
        var activeID: UUID?
        if let idString = UserDefaults.standard.string(forKey: "ClaudeUsageBar.activeProfileID") {
            activeID = UUID(uuidString: idString)
        }
        save(StoredState(profiles: oldProfiles, activeProfileID: activeID))
    }
}
