import Foundation

/// Pure, side-effect-free formatting helpers for percentages, reset
/// countdowns, and text progress bars. Kept separate from the UI layer so
/// they're trivially unit-testable.
enum UsageFormatter {
    private static let isoWithFractionalSeconds: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f
    }()
    private static let iso = ISO8601DateFormatter()
    private static let clockFormat: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "HH:mm"
        return f
    }()
    static let timestampFormat: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "HH:mm:ss"
        return f
    }()

    static func parseDate(_ isoString: String?) -> Date? {
        guard let isoString else { return nil }
        return isoWithFractionalSeconds.date(from: isoString) ?? iso.date(from: isoString)
    }

    /// `utilization` from `/api/oauth/usage` is already a `0...100` percent
    /// (confirmed live: a account at "1%" per the CLI's own `/usage` reports
    /// `utilization: 1.0`, not `0.01`) — round, don't rescale.
    ///
    /// A previous version of this function guessed at a `0...1` fraction
    /// format too (`raw <= 1.0 ? raw * 100 : raw`), which silently turned
    /// any *real* 0-1% reading into 0-100%: `1.0` (meaning "1%") satisfied
    /// `raw <= 1.0` and got multiplied into `100`. Low, healthy usage was
    /// the one case that heuristic got backwards — everything above 1%
    /// happened to look "correct" purely by accident, which is why it went
    /// unnoticed. Clauddy's equivalent code (a separate, independent
    /// implementation against the same endpoint) also takes the value as-is
    /// with no rescaling, which matches what the live response shows.
    static func percent(_ raw: Double?) -> Int {
        guard let raw else { return 0 }
        return Int(raw.rounded())
    }

    static func resetDescription(_ isoString: String?) -> String {
        guard let date = parseDate(isoString) else { return L10n.resetUnknown }
        let now = Date()
        if date <= now { return L10n.resetNow }
        let interval = date.timeIntervalSince(now)
        let hours = Int(interval) / 3600
        let minutes = (Int(interval) % 3600) / 60
        let relative: String
        if hours >= 24 {
            relative = L10n.resetInDays(hours / 24)
        } else if hours > 0 {
            relative = L10n.resetInHoursMinutes(hours, minutes)
        } else {
            relative = L10n.resetInMinutes(minutes)
        }
        return L10n.resetAt(relative: relative, clock: clockFormat.string(from: date))
    }

    /// `1_600_000 -> "1.6M"`, `234_000 -> "234K"`, `950 -> "950"` — token
    /// counts read straight off local logs run into the millions, so a raw
    /// integer would dominate the row.
    static func compactTokens(_ n: Int) -> String {
        let value = Double(n)
        switch abs(n) {
        case 1_000_000...: return String(format: "%.1fM", value / 1_000_000)
        case 1_000...: return String(format: "%.0fK", value / 1_000)
        default: return String(n)
        }
    }

    static func textBar(_ pct: Int, width: Int = 12) -> String {
        let (filled, empty) = textBarComponents(pct, width: width)
        return filled + empty
    }

    /// Filled vs. empty glyph runs, split out so callers (the menu builder)
    /// can color each run separately instead of one flat string.
    static func textBarComponents(_ pct: Int, width: Int = 12) -> (filled: String, empty: String) {
        let filledCount = max(0, min(width, Int((Double(pct) / 100.0 * Double(width)).rounded())))
        return (String(repeating: "█", count: filledCount), String(repeating: "░", count: width - filledCount))
    }
}
