import ArclightCore
import Foundation

extension ChatController {
    func recordSceneRevisions() {
        guard let i = transcript.items.lastIndex(where: { $0.kind == .user }),
            transcript.items[i].checkpoint != nil
        else { return }
        // Read disk only. Never flush an in-progress manual edit into the turn's end boundary.
        transcript.items[i].sceneRevisionsAfter = try? ProjectStore(url: project).scenes.mapValues(\.rev)
    }

    private func restoreScenes(from index: Int) -> ChatRestoreResult {
        guard let start = transcript.items[index].checkpoint else { return .unavailable }
        var end = start
        for message in transcript.items[index...] where message.kind == .user {
            guard let after = message.sceneRevisionsAfter else {
                return .init(error: "This message has no verified end checkpoint.")
            }
            guard message.checkpoint == end else {
                return .init(error: "Scenes changed between messages.")
            }
            end = after
        }
        return revert(start, end)
    }

    private func report(_ result: ChatRestoreResult) {
        transcript.items.append(ChatItem(kind: result.succeeded ? .notice : .error, text: result.message))
        if !result.restored.isEmpty || !result.succeeded {
            // Keep local filesystem error details out of the next provider request.
            let status = result.succeeded ? "completed" : "incomplete"
            let verified = result.restored.isEmpty ? "none" : result.restored.joined(separator: ", ")
            aside =
                "[Scene restore \(status). Verified restores: \(verified). Read the current project before editing.]"
        }
        revision += 1
        persist()
    }

    func revertTurn(_ item: ChatItem) {
        guard canGoBack(item), let i = transcript.items.firstIndex(where: { $0.id == item.id }) else { return }
        report(restoreScenes(from: i))
    }

    private func rewindTo(_ item: ChatItem) -> [ChatAttachment]? {
        guard canGoBack(item), let i = transcript.items.firstIndex(where: { $0.id == item.id }) else { return nil }
        let result = restoreScenes(from: i)
        guard result.succeeded else { report(result); return nil }
        let files = item.attachments ?? []
        transcript.items.removeSubrange(i...)
        transcript.plan = nil
        queue = []
        // Replaying native history after switching providers can restore unrelated later turns.
        transcript.history = []
        if let turn = transcript.turns.firstIndex(where: { $0.item == item.id }) {
            transcript.turns.removeSubrange(turn...)
        }
        aside =
            "[The user rewrote a message. \(result.message) Project settings, project audio, thumbnails and assets were kept. Read the current project before editing.]"
        transcript.cliSession = nil
        resetBackend()
        return files
    }

    @discardableResult func commitInlineEdit(_ item: ChatItem, newText: String) -> Bool {
        let trimmed = newText.trimmingCharacters(in: .whitespacesAndNewlines)
        let existingFiles = item.attachments ?? []
        guard !trimmed.isEmpty || !existingFiles.isEmpty else { return false }
        guard let files = rewindTo(item) else { return false }
        revision += 1
        post(trimmed, files: files)
        return true
    }

    func persist() {
        guard !deleted else { return }
        transcript.updated = Date()
        let t = transcript, p = project
        persistence.submit(t.id) { try t.save(project: p) }
        onChange()
    }
}
