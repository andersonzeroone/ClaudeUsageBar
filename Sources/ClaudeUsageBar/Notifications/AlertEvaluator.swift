import Foundation

/// A rate-limit window this app alerts on. Kept as an unlocalized identity —
/// `AlertEvaluator`'s armed-set keys are built from `rawValue`, not from a
/// display string, so switching `AppLanguage` mid-session can't desync the
/// "already notified" state from what's actually armed.
enum AlertScope: String {
    case session
    case weekly
}

/// Decides which threshold crossings deserve a notification this refresh.
/// Pure — no I/O, no AppKit — so it stays trivially testable and mirrors the
/// `Formatting` layer's style even though it lives under `Notifications/`.
enum AlertEvaluator {
    struct Due {
        let scope: AlertScope
        let threshold: Int
        let pct: Int
    }

    /// `armed` holds `"<scope>:<threshold>"` keys already notified for the
    /// current crossing. A threshold re-arms the moment usage drops back
    /// below it (e.g. after a session/weekly reset), so the same crossing
    /// can notify again later — same idea as Clauddy's `armed` Set.
    static func evaluate(
        armed: Set<String>,
        sessionPct: Int,
        weeklyPct: Int,
        thresholds: [Int] = AlertSettings.thresholds
    ) -> (armed: Set<String>, due: [Due]) {
        var armed = armed
        var due: [Due] = []
        let scopes: [(AlertScope, Int)] = [(.session, sessionPct), (.weekly, weeklyPct)]
        for (scope, pct) in scopes {
            for threshold in thresholds {
                let key = "\(scope.rawValue):\(threshold)"
                if pct >= threshold {
                    guard !armed.contains(key) else { continue }
                    armed.insert(key)
                    due.append(Due(scope: scope, threshold: threshold, pct: pct))
                } else {
                    armed.remove(key)
                }
            }
        }
        return (armed, due)
    }
}
