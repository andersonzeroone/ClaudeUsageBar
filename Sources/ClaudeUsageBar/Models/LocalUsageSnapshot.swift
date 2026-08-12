import Foundation

/// One entry in the "by model, last 7 days" breakdown.
struct ModelUsage {
    let label: String
    let tokens: Int
}

/// What Claude Code appears to be doing right now, inferred from the last
/// `tool_use` in the most recently modified session log (or plan mode,
/// which wins over any tool). Mirrors Clauddy's activity classification.
enum ClaudeActivity {
    case editing, reading, running, researching, delegating, planning, waiting, working
}

/// Aggregated view over local session logs (`~/.claude/projects/**/*.jsonl`)
/// — everything the live `/api/oauth/usage` endpoint doesn't report.
/// Computed by `JSONLScanner`. Starts empty; fields are filled in one
/// feature at a time.
struct LocalUsageSnapshot {
    var byModel: [ModelUsage] = []
    /// Tokens since local midnight (calendar day, not a rolling 24h window).
    var todayTokens: Int = 0
    /// Tokens over the trailing 30 calendar days, today included.
    var monthTokens: Int = 0
    /// Per-day totals over the trailing 30 calendar days — index 0 is the
    /// oldest day, index 29 (`.last`) is today. Always 30 entries once
    /// populated by `JSONLScanner`, even if some days are 0.
    var days30: [Int] = []
    /// Tokens/minute averaged over the last 5 minutes — 0 when nothing has
    /// run recently, not a stale rate from long ago.
    var tokensPerMinute: Int = 0
    /// `nil` when no signal was found, or no session log exists at all.
    var activity: ClaudeActivity?
    /// Milliseconds since the most recently modified log file was touched;
    /// `.infinity` if no logs were found.
    var lastActivityMs: Double = .infinity

    /// The poll cadence here is 60s, coarser than Clauddy's 4s local poll,
    /// so a tight "active right now" window would almost always read false
    /// at the moment of a snapshot. 2 minutes gives the status line a fair
    /// chance of catching genuinely recent activity without going stale.
    static let activeThresholdMs: Double = 120_000
    /// Beyond this, "idle" (still has a session, just not doing anything
    /// right now) becomes "sleeping" (nothing for a good while).
    static let sleepThresholdMs: Double = 30 * 60 * 1000
    var isActive: Bool { lastActivityMs <= Self.activeThresholdMs }

    enum ActivityStatus {
        case active(ClaudeActivity)
        case idle
        case sleeping
    }

    /// `nil` only when no session log exists at all — otherwise always
    /// something to say, so the status line doesn't just vanish the moment
    /// nothing is actively running.
    var status: ActivityStatus? {
        guard lastActivityMs.isFinite else { return nil }
        if isActive { return .active(activity ?? .working) }
        return lastActivityMs < Self.sleepThresholdMs ? .idle : .sleeping
    }
}
