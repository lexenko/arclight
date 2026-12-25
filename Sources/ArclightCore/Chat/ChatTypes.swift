import Foundation

public enum ChatModel: String, CaseIterable, Codable, Sendable {
    case opus = "claude-opus-5-5"
    case sonnet = "claude-sonnet-5-5"
    case haiku = "claude-haiku-5-5"

    public var label: String {
        switch self {
        case .opus: return "Opus 5.5"
        case .sonnet: return "Sonnet 5.5"
        case .haiku: return "Haiku 5.5"
        }
    }

    public var summary: String {
        switch self {
        case .opus: return "Best results, slower"
        case .sonnet: return "Fast and capable"
        case .haiku: return "Fastest, for small edits"
        }
    }

    var hasServerFallback: Bool { self != .haiku }
}

public enum ChatEffort: String, CaseIterable, Codable, Sendable {
    case low, medium, high
    public var label: String { rawValue.prefix(1).uppercased() + rawValue.dropFirst() }
}

public enum ChatBackendKind: String, Codable, Sendable {
    case openAI, openRouter, ollama, lmStudio, llamaCpp, compatible
    case api, gateway, cli, hermes, codex, antigravity, opencode, gemini
}

public enum ChatToolPrefix {
    public static func strip(_ raw: String) -> String {
        if raw.hasPrefix("mcp__arclight__") || raw.hasPrefix("mcp__editor_arclight_") {
            let afterMcp = raw.dropFirst("mcp__".count)
            if let sep = afterMcp.range(of: "__") {
                return String(afterMcp[sep.upperBound...])
            }
        }
        if raw.hasPrefix("mcp_arclight_") {
            return String(raw.dropFirst("mcp_arclight_".count))
        }
        return raw
    }
}

public enum ChatEvent: Sendable, Equatable {
    case text(String)
    case thinking(String)
    case toolStart(id: String, name: String, input: String)
    case toolEnd(id: String, ok: Bool, summary: String, image: Data?)
    case notice(String)
    case reviewHeld(ReviewHold)
    case choice(ChatChoice)
    case approval(ChatApproval)
    case plan(ChatPlan)
    case usage(ChatUsage)
    case limits(ChatLimits)
}

public struct ChatItem: Codable, Equatable, Identifiable, Sendable {
    public enum Kind: String, Codable, Sendable {
        case user, assistant, thinking, tool, notice, error, choice, approval
    }
    public var id: String
    public var kind: Kind
    public var text: String
    public var tool: String?
    public var input: String?
    public var ok: Bool?
    public var image: Data?
    public var choice: ChatChoice?
    public var approval: ChatApproval?
    public var attachments: [ChatAttachment]?
    public var started: Date?
    public var duration: Double?
    public var created: Date?
    public var checkpoint: [String: Int]?
    public var sceneRevisionsAfter: [String: Int]?
    public var historyCount: Int?
    public var preservesChoice: Bool?
    public var reviewHold: ReviewHold?
    /// Interpret short audio feedback against the cut the user actually saw.
    public var audioFeedback: NegationResolution?

    public init(
        id: String = UUID().uuidString, kind: Kind, text: String, tool: String? = nil, input: String? = nil,
        ok: Bool? = nil, choice: ChatChoice? = nil, attachments: [ChatAttachment]? = nil, created: Date? = Date()
    ) {
        self.id = id; self.kind = kind; self.text = text; self.tool = tool; self.input = input; self.ok = ok
        self.choice = choice
        self.attachments = attachments
        self.created = created
    }

    enum CodingKeys: String, CodingKey {
        case id, kind, text, tool, input, ok, choice, approval, attachments, started, duration, created, checkpoint
        case historyCount, preservesChoice, sceneRevisionsAfter, reviewHold, audioFeedback
    }
}
