import Foundation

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
    /// Set by the local editor socket for a generated asset import. Removed before displaying the card.
    public var imageSession: String?

    /// Transient metadata from the project socket. Never inferred from the tool name or its text.
    public struct ListeningScope: Codable, Equatable, Sendable {
        public let connection: UUID
        public let scene: String
        // Set by the editor-launched Codex process, never by a tool argument.
        public let author: UUID?
        public init(connection: UUID, scene: String, author: UUID? = nil) {
            self.connection = connection
            self.scene = scene
            self.author = author
        }
    }
    public var listeningScope: ListeningScope?

    public init(id: String, tool: String, detail: String, options: [Option], answer: String? = nil) {
        self.id = id; self.tool = tool; self.detail = detail; self.options = options; self.answer = answer
    }
}
