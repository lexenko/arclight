import ArclightCore
import Foundation

extension ChatController {
    func revertTurn(_ item: ChatItem) {
        guard canGoBack(item), let c = item.checkpoint else { return }
        let scenes = revert(c)
        let what =
            scenes.isEmpty ? "Nothing had changed since this message." : "Put back: \(scenes.joined(separator: ", "))."
        transcript.items.append(ChatItem(kind: .notice, text: "Reverted this turn. \(what)"))
        if !scenes.isEmpty {
            aside =
                "[The user reverted the changes made after their message “\(item.text.prefix(120))”. "
                + "Scenes put back to how they were before it: \(scenes.joined(separator: ", ")). Read a scene again before editing it.]"
        }
        revision += 1
        persist()
    }

    private func rewindTo(_ item: ChatItem) -> [ChatAttachment]? {
        guard canGoBack(item), let c = item.checkpoint, let i = transcript.items.firstIndex(where: { $0.id == item.id })
        else { return nil }
        let scenes = revert(c)
        let files = item.attachments ?? []
        transcript.items.removeSubrange(i...)
        transcript.plan = nil
        queue = []
        // Replaying native history after switching providers can restore unrelated later turns.
        transcript.history = []
        if let turn = transcript.turns.firstIndex(where: { $0.item == item.id }) {
            transcript.turns.removeSubrange(turn...)
        }
        if transcript.cliSession != nil {
            aside =
                "[The user went back to an earlier message and rewrote it. Everything you did after that point was "
                + "undone (scenes put back: \(scenes.isEmpty ? "none" : scenes.joined(separator: ", "))). "
                + "Disregard your work after it and read scenes again before editing.]"
        }
        transcript.cliSession = nil
        backend?.close()
        backend = nil
        backendConfig = ""
        return files
    }

    func commitInlineEdit(_ item: ChatItem, newText: String) {
        let trimmed = newText.trimmingCharacters(in: .whitespacesAndNewlines)
        let existingFiles = item.attachments ?? []
        guard !trimmed.isEmpty || !existingFiles.isEmpty else { return }
        guard let files = rewindTo(item) else { return }
        revision += 1
        post(trimmed, files: files)
    }

    func persist() {
        guard !deleted else { return }
        transcript.updated = Date()
        let t = transcript, p = project
        persistence.submit(t.id) { try t.save(project: p) }
        onChange()
    }
}
