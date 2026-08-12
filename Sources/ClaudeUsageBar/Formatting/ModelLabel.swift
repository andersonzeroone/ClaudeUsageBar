import Foundation

/// Maps a raw model id (`claude-sonnet-5`, `claude-opus-4-8`, the legacy
/// `claude-3-5-sonnet`, `<synthetic>`, ...) to a friendly label ("Sonnet 5",
/// "Opus 4.8"). Pure string transform, ported from Clauddy's `labelFor`.
enum ModelLabel {
    private static let versionAfterFamily = try! NSRegularExpression(
        pattern: #"(?:opus|sonnet|haiku|fable|mythos)-(\d{1,2})(?:-(\d{1,2}))?(?!\d)"#
    )
    private static let legacyVersionBeforeFamily = try! NSRegularExpression(pattern: #"-(\d)-(\d+)"#)

    static func label(for rawModel: String?) -> String {
        guard let rawModel, !rawModel.isEmpty else { return L10n.modelUnknown }
        let m = rawModel.lowercased()
        let family: String?
        if m.contains("opus") { family = "Opus" }
        else if m.contains("sonnet") { family = "Sonnet" }
        else if m.contains("haiku") { family = "Haiku" }
        else if m.contains("fable") { family = "Fable" }
        else if m.contains("mythos") { family = "Mythos" }
        else { family = nil }
        guard let family else { return rawModel }

        let full = NSRange(m.startIndex..., in: m)
        if let match = versionAfterFamily.firstMatch(in: m, range: full), let version = groups(match, in: m) {
            return version.minor.map { "\(family) \(version.major).\($0)" } ?? "\(family) \(version.major)"
        }
        if let match = legacyVersionBeforeFamily.firstMatch(in: m, range: full), let version = groups(match, in: m) {
            return version.minor.map { "\(family) \(version.major).\($0)" } ?? "\(family) \(version.major)"
        }
        return family
    }

    private static func groups(_ match: NSTextCheckingResult, in s: String) -> (major: String, minor: String?)? {
        guard let majorRange = Range(match.range(at: 1), in: s) else { return nil }
        let minorRange = match.range(at: 2).location != NSNotFound ? Range(match.range(at: 2), in: s) : nil
        return (String(s[majorRange]), minorRange.map { String(s[$0]) })
    }
}
