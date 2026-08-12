import Foundation

/// Whether native notifications fire when usage crosses a threshold.
/// Persisted in `UserDefaults`, same pattern as `AppLanguage`. Thresholds
/// are fixed for now (not user-editable) — the app has no window/text-input
/// surface to edit them, only the `NSMenu` chrome.
enum AlertSettings {
    private static let enabledKey = "ClaudeUsageBar.alertsEnabled"

    /// Percent thresholds that trigger a notification, checked against both
    /// the session (5h) and weekly (7d) windows. Mirrors Clauddy's defaults.
    static let thresholds = [80, 95]

    static var enabled: Bool {
        get { UserDefaults.standard.object(forKey: enabledKey) as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: enabledKey) }
    }
}
