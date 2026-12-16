import Foundation

extension ChatTranscript {
    public func handoff(excluding id: String?) -> String? {
        var recent = [String]()
        var remaining = 4300
        let mutations: Set<String> = [
            "scene_create", "scene_apply", "scene_delete", "image_generate", "asset_import", "asset_write",
            "style_set", "style_apply", "sound_generate", "sound_import", "sound_synth", "voice_generate",
        ]
        var toolBudget = 1000
        let first = items.first { $0.kind == .user && $0.id != id }
        for item in items.reversed() where (item.id != id || item.kind == .choice) && item.id != first?.id {
            let text: String
            switch item.kind {
            case .user, .assistant, .error: text = item.text
            case .choice:
                guard let c = item.choice else { continue }
                let options = c.options.filter { c.answer?.picked.contains($0.id) ?? true }
                let refs = options.map { option in
                    [option.title, option.visual?.scene, option.sound?.clip.src, option.note]
                        .compactMap { $0 }.joined(separator: " ")
                }
                let status = c.answer.map(c.resultText) ?? "Pending"
                text = ([status, c.question] + refs + [c.body ?? ""]).joined(separator: " ")
            case .tool where item.ok == true && mutations.contains(item.tool ?? ""):
                guard toolBudget > 0 else { continue }
                text = "\(item.tool ?? "") \(item.text.prefix(160))"
                toolBudget -= text.count
            default: continue
            }
            let snippet = text.count > 800 ? String(text.prefix(550)) + "… " + text.suffix(248) : text
            let line = "\(item.kind.rawValue): \(snippet)"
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
