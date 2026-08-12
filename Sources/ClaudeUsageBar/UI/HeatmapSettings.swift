import Foundation

/// Whether the 30-day heatmap section is shown in the dropdown. Persisted
/// in `UserDefaults`, same pattern as `AlertSettings`/`AppLanguage` — the
/// grid is the most visually heavy section, so some people may want to
/// hide it without losing the rest of the local analytics (by-model,
/// today/month, throughput, status line all stay regardless).
enum HeatmapSettings {
    private static let enabledKey = "ClaudeUsageBar.heatmapEnabled"

    static var enabled: Bool {
        get { UserDefaults.standard.object(forKey: enabledKey) as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: enabledKey) }
    }
}
