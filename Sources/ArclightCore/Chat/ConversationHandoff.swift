import Foundation

extension ChatTranscript {
    public func handoff(excluding id: String?) -> String? {
        var recent = [String]()
        var remaining = 4300
        let first = items.first { $0.kind == .user && $0.id != id }
        for item in items.reversed() where item.id != id && item.id != first?.id {
            let text: String
            switch item.kind {
            case .user, .assistant, .error: text = item.text
            case .choice:
                guard let c = item.choice else { continue }
                text = c.answer.map(c.resultText) ?? "Pending: " + c.question
            case .tool where item.ok == true && item.tool?.hasPrefix("scene_") == true && item.tool != "scene_get":
                text = "\(item.tool ?? "") \(item.text.prefix(140))"
            default: continue
            }
            let line = "\(item.kind.rawValue): \(text.prefix(800))"
            recent.append(String(line.prefix(remaining)))
            remaining -= line.count + 1
            if remaining <= 0 { break }
        }
        if let first { recent.append("Original request: " + first.text.prefix(1100)) }
        guard !recent.isEmpty else { return nil }
        return """
            <conversation_handoff>
            Earlier context only. Follow the latest request. Verify interrupted edits in the open project.
            \(recent.reversed().joined(separator: "\n"))
            </conversation_handoff>
            """
    }
}
