import Foundation

/// The subset of a tail line's shape needed to spot a tool call or a
/// plan-mode marker — distinct from `LocalLogLine` because these lines
/// (`type: "permission-mode"` / `"mode"`) don't carry a `message` at all,
/// and reusing one strict model for every line shape in the file would
/// reject the very lines this detector is looking for.
private struct TailLine: Decodable {
    let type: String
    let mode: String?
    let permissionMode: String?
    let message: LocalLogMessage?
}

/// Infers what Claude Code is doing right now from the tail of the most
/// recently modified session log: the latest `tool_use` block, with plan
/// mode winning over any tool. Pure — takes already-read lines, does no
/// file I/O itself (that's `JSONLScanner`'s job). Mirrors Clauddy's
/// `detectActivity`.
enum ActivityDetector {
    private static let toolActivity: [String: ClaudeActivity] = [
        "Edit": .editing, "MultiEdit": .editing, "Write": .editing, "NotebookEdit": .editing,
        "Read": .reading, "Grep": .reading, "Glob": .reading, "LS": .reading,
        "Bash": .running, "BashOutput": .running, "KillShell": .running,
        "WebSearch": .researching, "WebFetch": .researching,
        "Task": .delegating, "Agent": .delegating,
        "TodoWrite": .planning, "ExitPlanMode": .planning,
        "AskUserQuestion": .waiting,
    ]

    /// `lines` is a chunk of raw JSONL text (oldest first) — typically the
    /// last ~128KB of a session log. Scans backward from the newest line,
    /// same idea as Clauddy, and stops once both a tool and a plan-mode
    /// marker are found or 200 lines have been checked.
    ///
    /// The window is wider than Clauddy's original 80 lines / 64KB: current
    /// Claude Code logs interleave a lot of non-tool chatter between actual
    /// tool calls — `attachment`/`hook_success` events, `queue-operation`,
    /// `last-prompt`, `custom-title`, `mode` pings — so a run of pure
    /// "thinking"/"text" turns can push the last real `tool_use` outside a
    /// tighter window even when it happened only a couple of turns ago.
    static func detect(lines: [Substring]) -> ClaudeActivity? {
        var activity: ClaudeActivity?
        var planMode: String?
        let decoder = JSONDecoder()

        for line in lines.suffix(200).reversed() {
            guard let data = line.data(using: .utf8),
                  let parsed = try? decoder.decode(TailLine.self, from: data)
            else { continue }

            if planMode == nil, parsed.type == "permission-mode" || parsed.type == "mode" {
                planMode = parsed.mode ?? parsed.permissionMode
            }
            if activity == nil, let blocks = parsed.message?.content {
                if let lastTool = blocks.last(where: { $0.type == "tool_use" }) {
                    activity = toolActivity[lastTool.name ?? ""] ?? .working
                }
            }
            if activity != nil, planMode != nil { break }
        }

        return planMode == "plan" ? .planning : activity
    }
}
