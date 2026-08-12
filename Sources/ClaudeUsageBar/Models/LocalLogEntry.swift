import Foundation

/// One line of a Claude Code session log (`~/.claude/projects/**/*.jsonl`)
/// — only the fields this app reads. `Decodable` ignores everything else
/// the CLI writes, and decoding line-by-line (see `JSONLScanner`) means one
/// malformed line can't break the rest of the file.
struct LocalLogLine: Decodable {
    let type: String
    let timestamp: String?
    let uuid: String?
    let requestId: String?
    let message: LocalLogMessage?
}

struct LocalLogMessage: Decodable {
    let id: String?
    let model: String?
    let usage: LocalLogUsage?
    let content: [LocalLogContentBlock]?
}

struct LocalLogUsage: Decodable {
    let inputTokens: Int?
    let outputTokens: Int?
    let cacheReadInputTokens: Int?
    let cacheCreationInputTokens: Int?

    enum CodingKeys: String, CodingKey {
        case inputTokens = "input_tokens"
        case outputTokens = "output_tokens"
        case cacheReadInputTokens = "cache_read_input_tokens"
        case cacheCreationInputTokens = "cache_creation_input_tokens"
    }

    var total: Int {
        (inputTokens ?? 0) + (outputTokens ?? 0) + (cacheReadInputTokens ?? 0) + (cacheCreationInputTokens ?? 0)
    }
}

/// A block inside `message.content` — only `type` and (for `tool_use`)
/// `name` matter here; text, thinking signatures, and tool-input payloads
/// are left undecoded.
struct LocalLogContentBlock: Decodable {
    let type: String
    let name: String?
}
