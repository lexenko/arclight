public enum ChangeSource: String, Codable, Sendable {
    case ai = "claude"
    case editor
    case cli
}
