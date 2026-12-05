import Foundation

/// Copies shared customization — plugins, MCP servers, skills, agents —
/// from a reference profile into another one. (`rules/` is intentionally
/// excluded — see `copyCustomizationDirs`.)
///
/// `CLAUDE_CONFIG_DIR` isolates *everything*, not just auth: a brand-new
/// profile starts with none of the plugins/MCP servers/skills configured on
/// any other profile, confirmed by hand (`claude mcp list` under a new
/// profile showed only what a real login scaffolds — nothing else — until
/// this was built). This runs once, automatically, right after a new
/// profile's login is verified, so that gap doesn't have to be fixed
/// manually every time.
///
/// **MCP servers are copied wholesale, including any that carry an API key
/// or token** — the user asked for zero manual steps, and these are all
/// their own accounts on their own Mac. The trade-off: a credential in the
/// default profile's `.claude.json` is duplicated into the target's.
///
/// **Only ever writes into `target`'s own directory.** Never touches
/// `source`, any other existing profile, or live session state (`sessions/`,
/// `history.jsonl`, `projects/`, `session-env/`, `file-history/`,
/// `paste-cache/`, `daemon*`, `ide/`, `shell-snapshots/`, `backups/`) in
/// either direction — this must never risk disturbing a currently-running
/// `claude` session under any profile, including the one this very process
/// might itself be running under.
enum ProfileSync {
    struct Result {
        var copiedPlugins = false
        var copiedSkillsAgents = false
        var mergedMCPServers: [String] = []
        var removedMCPServers: [String] = []
    }

    @discardableResult
    static func syncCustomizations(from source: AccountProfile, into target: AccountProfile) -> Result {
        var result = Result()
        let sourceDir = CredentialsStore.configRootDir(for: source)
        let targetDir = CredentialsStore.configRootDir(for: target)
        guard sourceDir != targetDir, FileManager.default.fileExists(atPath: sourceDir) else { return result }

        result.copiedPlugins = copyPlugins(sourceDir: sourceDir, targetDir: targetDir)
        mergeSettings(sourceDir: sourceDir, targetDir: targetDir)
        (result.mergedMCPServers, result.removedMCPServers) = mergeMCPServers(source: source, target: target)
        result.copiedSkillsAgents = copyCustomizationDirs(sourceDir: sourceDir, targetDir: targetDir)

        return result
    }

    /// `plugins/` entry by entry — a fresh login already scaffolds a near-empty
    /// one, so each entry is removed before being replaced rather than merged.
    ///
    /// `plugins/cache/` is skipped: it is regenerable — Claude Code refills it
    /// on demand from `marketplaces/` — and by far the biggest thing in there
    /// (checked out git repos plus leftover `temp_git_*` dirs), so replicating
    /// it into every profile only burns disk.
    private static let skippedPluginEntries: Set<String> = ["cache"]

    private static func copyPlugins(sourceDir: String, targetDir: String) -> Bool {
        let src = (sourceDir as NSString).appendingPathComponent("plugins")
        let dst = (targetDir as NSString).appendingPathComponent("plugins")
        guard FileManager.default.fileExists(atPath: src),
              let entries = try? FileManager.default.contentsOfDirectory(atPath: src)
        else { return false }

        try? FileManager.default.createDirectory(atPath: dst, withIntermediateDirectories: true)
        var copiedAny = false
        for entry in entries where !skippedPluginEntries.contains(entry) {
            let entrySrc = (src as NSString).appendingPathComponent(entry)
            let entryDst = (dst as NSString).appendingPathComponent(entry)
            try? FileManager.default.removeItem(atPath: entryDst)
            copiedAny = cloneItem(atPath: entrySrc, toPath: entryDst) || copiedAny
        }
        return copiedAny
    }

    /// APFS copy-on-write clone: returns immediately and consumes no extra
    /// disk until one side is written to, where `copyItem` duplicates every
    /// byte. Falls back to a plain copy when `clonefile` can't be used
    /// (non-APFS volume, or a cross-filesystem copy).
    private static func cloneItem(atPath src: String, toPath dst: String) -> Bool {
        if clonefile(src, dst, 0) == 0 { return true }
        return (try? FileManager.default.copyItem(atPath: src, toPath: dst)) != nil
    }

    /// `skills/` and `agents/` — personal customization, not account-specific,
    /// so a straight copy (not a merge) is correct; a brand-new profile doesn't
    /// have these directories yet.
    ///
    /// `rules/` is deliberately NOT copied: Claude Code reads the default
    /// profile's `~/.claude/rules/` *in addition to* the active profile's own,
    /// in the same session. Copying it therefore doesn't replicate the rules,
    /// it loads every one of them twice into the system prompt — measured at
    /// ~35KB (~9k tokens) per turn, with the two copies free to drift apart and
    /// contradict each other. Leaving `~/.claude/rules/` as the single source
    /// already reaches every profile.
    private static func copyCustomizationDirs(sourceDir: String, targetDir: String) -> Bool {
        var copiedAny = false
        for dir in ["skills", "agents"] {
            let src = (sourceDir as NSString).appendingPathComponent(dir)
            let dst = (targetDir as NSString).appendingPathComponent(dir)
            guard FileManager.default.fileExists(atPath: src) else { continue }
            if FileManager.default.fileExists(atPath: dst) { try? FileManager.default.removeItem(atPath: dst) }
            try? FileManager.default.copyItem(atPath: src, toPath: dst)
            copiedAny = copiedAny || FileManager.default.fileExists(atPath: dst)
        }
        return copiedAny
    }

    /// Merges `enabledPlugins`/`extraKnownMarketplaces` into the target's
    /// `settings.json` — merges those two keys only, so anything
    /// profile-specific already in the target's file (e.g. `theme`) is
    /// left alone.
    /// `hooks` is the one settings.json key deliberately left alone: the
    /// default profile's own hooks are generated with paths baked in
    /// (e.g. `~/.claude/hooks/...`) that would point at the *source*
    /// profile's directory if copied verbatim into another one. Every
    /// other top-level key — `statusLine`, `enabledPlugins`,
    /// `extraKnownMarketplaces`, `theme`, `tui`, `permissions`,
    /// `agentPushNotifEnabled`, anything added later — is copied wholesale,
    /// overwriting the target's existing value.
    private static let unsafeSettingsKeys: Set<String> = ["hooks"]

    private static func mergeSettings(sourceDir: String, targetDir: String) {
        let sourcePath = (sourceDir as NSString).appendingPathComponent("settings.json")
        let targetPath = (targetDir as NSString).appendingPathComponent("settings.json")
        guard let sourceData = FileManager.default.contents(atPath: sourcePath),
              let sourceJSON = (try? JSONSerialization.jsonObject(with: sourceData)) as? [String: Any]
        else { return }

        var targetJSON: [String: Any] = [:]
        if let targetData = FileManager.default.contents(atPath: targetPath),
           let decoded = (try? JSONSerialization.jsonObject(with: targetData)) as? [String: Any] {
            targetJSON = decoded
        }
        for (key, value) in sourceJSON where !unsafeSettingsKeys.contains(key) {
            targetJSON[key] = value
        }

        guard let outData = try? JSONSerialization.data(withJSONObject: targetJSON, options: [.prettyPrinted]) else { return }
        try? outData.write(to: URL(fileURLWithPath: targetPath), options: .atomic)
    }

    /// Names of the MCP servers the last sync copied into a profile, kept in
    /// that profile's own dir (not inside `.claude.json`, which Claude Code
    /// owns and rewrites).
    private static let syncedMCPStateFile = ".claude-accounts-synced-mcp.json"

    /// Mirrors `source`'s `.claude.json` `mcpServers` into `target`'s — no
    /// filtering. Entries already in the target with the same name are
    /// overwritten by the source's version. A server that an earlier sync
    /// copied over and that is now gone from the source is removed from the
    /// target too; servers added directly to the target are never touched.
    /// Returns `(merged, removed)`.
    private static func mergeMCPServers(source: AccountProfile, target: AccountProfile) -> ([String], [String]) {
        let sourcePath = CredentialsStore.claudeJSONPath(for: source)
        let targetPath = CredentialsStore.claudeJSONPath(for: target)
        let statePath = (CredentialsStore.configRootDir(for: target) as NSString)
            .appendingPathComponent(syncedMCPStateFile)
        // Source unreadable → do nothing (in particular, remove nothing).
        guard let sourceData = FileManager.default.contents(atPath: sourcePath),
              let sourceJSON = (try? JSONSerialization.jsonObject(with: sourceData)) as? [String: Any]
        else { return ([], []) }
        let servers = (sourceJSON["mcpServers"] as? [String: Any]) ?? [:]
        guard let targetData = FileManager.default.contents(atPath: targetPath),
              var targetJSON = (try? JSONSerialization.jsonObject(with: targetData)) as? [String: Any]
        else { return ([], []) }

        let previouslySynced = FileManager.default.contents(atPath: statePath)
            .flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String] } ?? []

        var targetServers = (targetJSON["mcpServers"] as? [String: Any]) ?? [:]
        var removed: [String] = []
        for name in previouslySynced where servers[name] == nil && targetServers[name] != nil {
            targetServers[name] = nil
            removed.append(name)
        }
        var merged: [String] = []
        for (name, config) in servers {
            targetServers[name] = config
            merged.append(name)
        }
        targetJSON["mcpServers"] = targetServers

        guard let outData = try? JSONSerialization.data(withJSONObject: targetJSON, options: [.prettyPrinted]),
              (try? outData.write(to: URL(fileURLWithPath: targetPath), options: .atomic)) != nil
        else { return ([], []) }

        // Only record what was synced once the target write succeeded.
        if let stateData = try? JSONSerialization.data(withJSONObject: merged.sorted(), options: [.prettyPrinted]) {
            try? stateData.write(to: URL(fileURLWithPath: statePath), options: .atomic)
        }
        return (merged, removed)
    }
}
