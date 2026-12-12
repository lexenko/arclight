import Foundation

/// A permission the agent asks for mid-turn (Hermes's own tools: shell, file writes). The turn waits for the
/// user's pick; Arclight's own tools and reads never ask.
public struct ChatApproval: Codable, Equatable, Identifiable, Sendable {
    public struct Option: Codable, Equatable, Identifiable, Sendable {
        public var id: String
        public var name: String
        public var kind: String
        public var allows: Bool { kind.hasPrefix("allow") }

        public init(id: String, name: String, kind: String) {
            self.id = id; self.name = name; self.kind = kind
        }
    }

    public var id: String
    public var tool: String
    public var detail: String
    public var options: [Option]
    public var answer: String?

    public init(id: String, tool: String, detail: String, options: [Option], answer: String? = nil) {
        self.id = id; self.tool = tool; self.detail = detail; self.options = options; self.answer = answer
    }

    public var allowOption: Option? { options.first { $0.allows } }
    public var denyOption: Option? { options.first { !$0.allows } }
}
