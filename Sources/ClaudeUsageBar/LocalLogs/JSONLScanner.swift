import Foundation

/// Reads local Claude Code session logs (`~/.claude/projects/**/*.jsonl`) —
/// the only type in the app allowed to touch that directory. Read-only,
/// same spirit as `CredentialsStore`.
///
/// An `actor`, not a plain enum: it caches each file's parsed entries keyed
/// by path (`fileCache`), skipping re-parsing when mtime/size haven't
/// changed — without that, a 60s poll over a large log directory would
/// re-read everything every cycle. Being an actor also means the blocking
/// `FileManager`/`JSONDecoder` work in `scan()` runs off the caller's
/// executor, so `StatusBarController` (`@MainActor`) never stalls on it —
/// it just `await`s the result.
actor JSONLScanner {
    static let shared = JSONLScanner()

    private struct CachedFile {
        let mtime: Date
        let size: Int
        let entries: [Entry]
    }

    private struct Entry {
        let ts: Date
        let model: String?
        let tokens: Int
        /// `"<message.id>:<requestId or uuid>"` — mirrors Clauddy's dedupe
        /// key so a log entry that appears twice (retries, resumed
        /// sessions) isn't double-counted. Left empty when both are absent,
        /// in which case the entry is never treated as a duplicate.
        let dedupeKey: String
    }

    private var fileCache: [String: CachedFile] = [:]

    /// `fileCache` is keyed by absolute path, so switching `profile` between
    /// calls just walks a different directory — no cross-profile collision,
    /// no cache to invalidate.
    func scan(profile: AccountProfile) -> LocalUsageSnapshot {
        let projectsDir = URL(fileURLWithPath: CredentialsStore.projectsDir(for: profile))
        let now = Date()
        let calendar = Calendar.current
        let todayStart = calendar.startOfDay(for: now)
        // 30 calendar days, today included — matches the window `monthTokens`
        // covers (and what the 30-day heatmap will bucket, in a later pass).
        let monthStart = calendar.date(byAdding: .day, value: -29, to: todayStart) ?? todayStart
        let weekAgo = now.addingTimeInterval(-7 * 24 * 3600)
        let fiveMinAgo = now.addingTimeInterval(-5 * 60)
        // A day's worth of slack before monthStart: a file modified just
        // before the boundary can still hold entries that fall inside it.
        let scanCutoff = monthStart.addingTimeInterval(-24 * 3600)

        var seen = Set<String>()
        var byModel: [String: Int] = [:]
        var todayTokens = 0
        var monthTokens = 0
        var last5mTokens = 0
        var days30 = [Int](repeating: 0, count: 30)
        var newestFile: URL?
        var newestMtime: Date?

        let files = walk(projectsDir, mtimeCutoff: scanCutoff)
        for (file, mtime) in files {
            if mtime > (newestMtime ?? .distantPast) {
                newestMtime = mtime
                newestFile = file
            }
            for entry in parse(file) {
                guard entry.ts >= monthStart else { continue }
                if !entry.dedupeKey.isEmpty {
                    guard !seen.contains(entry.dedupeKey) else { continue }
                    seen.insert(entry.dedupeKey)
                }
                monthTokens += entry.tokens
                if entry.ts >= todayStart { todayTokens += entry.tokens }
                if entry.ts >= fiveMinAgo { last5mTokens += entry.tokens }
                if entry.ts >= weekAgo {
                    let label = ModelLabel.label(for: entry.model)
                    byModel[label, default: 0] += entry.tokens
                }
                // Whole-day bucket, not a calendar recompute per entry — the
                // heatmap only needs day granularity, and this is called
                // once per log line.
                let dayIndex = min(29, max(0, Int(entry.ts.timeIntervalSince(monthStart) / 86400)))
                days30[dayIndex] += entry.tokens
            }
        }
        let sorted = byModel
            .map { ModelUsage(label: $0.key, tokens: $0.value) }
            .sorted { $0.tokens > $1.tokens }

        let lastActivityMs = newestMtime.map { now.timeIntervalSince($0) * 1000 } ?? .infinity
        let activity = newestFile.flatMap { ActivityDetector.detect(lines: readTail($0.path)) }

        return LocalUsageSnapshot(
            byModel: sorted,
            todayTokens: todayTokens,
            monthTokens: monthTokens,
            days30: days30,
            tokensPerMinute: last5mTokens / 5,
            activity: activity,
            lastActivityMs: lastActivityMs
        )
    }

    /// Every `.jsonl` file under `projectsDir` modified at/after `mtimeCutoff`,
    /// paired with its mtime so callers can find the most recently touched
    /// one without re-`stat`ing — a file untouched since before the window
    /// can't contain entries inside it, so skipping it avoids opening files
    /// that don't matter.
    private func walk(_ projectsDir: URL, mtimeCutoff: Date) -> [(url: URL, mtime: Date)] {
        guard let enumerator = FileManager.default.enumerator(
            at: projectsDir,
            includingPropertiesForKeys: [.contentModificationDateKey],
            options: [.skipsHiddenFiles]
        ) else { return [] }

        var result: [(url: URL, mtime: Date)] = []
        for case let url as URL in enumerator {
            guard url.pathExtension == "jsonl" else { continue }
            guard let values = try? url.resourceValues(forKeys: [.contentModificationDateKey]),
                  let mtime = values.contentModificationDate, mtime >= mtimeCutoff
            else { continue }
            result.append((url, mtime))
        }
        return result
    }

    /// The last `maxBytes` of a file, split into non-empty lines (oldest
    /// first) — enough to contain the most recent tool call without reading
    /// a potentially huge session log end to end just to check what's
    /// happening right now.
    private func readTail(_ path: String, maxBytes: Int = 131072) -> [Substring] {
        guard let handle = FileHandle(forReadingAtPath: path) else { return [] }
        defer { try? handle.close() }
        guard let size = try? handle.seekToEnd(), size > 0 else { return [] }
        let len = min(Int(size), maxBytes)
        do {
            try handle.seek(toOffset: size - UInt64(len))
            guard let data = try handle.read(upToCount: len),
                  let text = String(data: data, encoding: .utf8)
            else { return [] }
            return text.split(separator: "\n", omittingEmptySubsequences: true)
        } catch {
            return []
        }
    }

    private func parse(_ url: URL) -> [Entry] {
        let path = url.path
        guard let attrs = try? FileManager.default.attributesOfItem(atPath: path),
              let mtime = attrs[.modificationDate] as? Date,
              let size = attrs[.size] as? Int
        else { return [] }

        if let cached = fileCache[path], cached.mtime == mtime, cached.size == size {
            return cached.entries
        }

        guard let data = FileManager.default.contents(atPath: path),
              let raw = String(data: data, encoding: .utf8)
        else { return [] }

        let decoder = JSONDecoder()
        var entries: [Entry] = []
        for line in raw.split(separator: "\n", omittingEmptySubsequences: true) {
            guard let lineData = line.data(using: .utf8),
                  let parsed = try? decoder.decode(LocalLogLine.self, from: lineData),
                  parsed.type == "assistant",
                  let message = parsed.message,
                  let usage = message.usage,
                  message.model != "<synthetic>", // Claude Code's internal bookkeeping messages
                  let ts = UsageFormatter.parseDate(parsed.timestamp)
            else { continue }
            entries.append(Entry(
                ts: ts,
                model: message.model,
                tokens: usage.total,
                dedupeKey: (message.id?.isEmpty == false || (parsed.requestId ?? parsed.uuid) != nil)
                    ? "\(message.id ?? ""):\(parsed.requestId ?? parsed.uuid ?? "")"
                    : ""
            ))
        }
        fileCache[path] = CachedFile(mtime: mtime, size: size, entries: entries)
        return entries
    }
}
