import Foundation
import Testing

@testable import ArclightCore
@testable import ArclightEditor
@testable import ArclightMCP

@Suite(.serialized) struct ChatRestoreTests {
    private func project() throws -> TempProject {
        try TempProject("chat-restore", scenes: [Scene(id: "a", duration: 3), Scene(id: "b", duration: 3)])
    }

    private func rename(_ id: String, in store: ProjectStore, source: ChangeSource = .ai) throws {
        var scene = try store.scene(id)
        scene.name = "Edited \(id)"
        try store.save(scene: scene, source: source)
    }

    @Test(.requiresMetal, arguments: [false, true])
    func restoresOpenAndClosedScenes(pollFirst: Bool) throws {
        let p = try project()
        defer { p.remove() }
        let doc = try EditorDocument(url: p.url)
        let before = try #require(doc.chatCheckpoint())
        let server = MCPServer(projectPath: p.url.path)
        let apply = try #require(server.tools.first { $0.name == "scene_apply" })
        _ = try apply.run([
            "scene": "a", "rev": .number(Double(try p.store.scene("a").rev)),
            "ops": [["op": "scene", "name": "Agent"]],
        ])
        try p.store.reload()
        try rename("b", in: p.store)
        let after = p.store.scenes.mapValues(\.rev)
        if pollFirst { doc.poll() }
        #expect(doc.scene.name == (pollFirst ? "Agent" : nil))
        let result = doc.revertChat(to: before, through: after)
        #expect(result.succeeded)
        #expect(result.restored == ["a", "b"])
        try p.store.reload()
        for id in ["a", "b"] {
            let saved = try p.store.scene(id)
            #expect(saved.rev == (after[id] ?? 0) + 1)
            #expect(saved.name == nil)
            #expect(p.store.history(id).last?.source == ChangeSource.editor.rawValue)
            #expect(ActivityLog.read(project: p.url).contains { $0.scene == id && $0.revAfter == saved.rev })
        }
        let reopened = try EditorDocument(url: p.url)
        #expect(reopened.scene == doc.scene)
        #expect(doc.scene == doc.syncedScene)
        #expect(doc.baseRev == reopened.scene.rev)
        let repeated = doc.revertChat(to: before, through: after)
        #expect(repeated.succeeded && repeated.restored.isEmpty)
        #expect(repeated.outcomes["a"] == .unchanged)
    }

    @Test(.requiresMetal) func refusesManualEditsEvenWhenFollowedByAnAgentSave() throws {
        let p = try project()
        defer { p.remove() }
        let doc = try EditorDocument(url: p.url)
        let before = try #require(doc.chatCheckpoint())
        try rename("a", in: p.store)
        try rename("b", in: p.store, source: .editor)
        var b = try p.store.scene("b")
        b.duration = 12
        try p.store.save(scene: b, source: .ai)
        let result = doc.revertChat(to: before, through: p.store.scenes.mapValues(\.rev))
        #expect(result.outcomes["b"] == .diverged)
        #expect(!result.succeeded && result.restored.isEmpty)
        try p.store.reload()
        #expect(p.store.scenes["a"]?.name == "Edited a")
        #expect(p.store.scenes["b"]?.name == "Edited b")
    }

    @Test(.requiresMetal) func refusesLaterEditsAndConflictingDrafts() throws {
        let p = try project()
        defer { p.remove() }
        let doc = try EditorDocument(url: p.url)
        let before = try #require(doc.chatCheckpoint())
        try rename("a", in: p.store)
        let after = p.store.scenes.mapValues(\.rev)
        try rename("b", in: p.store)
        let result = doc.revertChat(to: before, through: after)
        #expect(result.outcomes["b"] == .diverged)
        doc.edit { $0.name = "Unsaved" }
        var a = try p.store.scene("a")
        a.duration = 9
        try p.store.save(scene: a, source: .ai)
        #expect(doc.chatCheckpoint() == nil)
        let conflict = doc.revertChat(to: before)
        #expect(!conflict.succeeded && conflict.restored.isEmpty)
        #expect(doc.scene.name == "Unsaved")
        try p.store.reload()
        #expect(try p.store.scene("a").duration == 9)
    }

    @Test(.requiresMetal) func reportsUnavailableAndUnsupportedScenesBeforeAnyWrite() throws {
        let p = try project()
        defer { p.remove() }
        let doc = try EditorDocument(url: p.url)
        let before = try #require(doc.chatCheckpoint())
        try rename("a", in: p.store)
        try p.store.deleteScene("b")
        try p.store.save(scene: Scene(id: "c", duration: 5), source: .ai)
        let rev = try #require(before["a"])
        try FileManager.default.removeItem(at: p.store.historyFile("a", rev))
        let result = doc.revertChat(to: before)
        #expect(result.outcomes == ["a": .expired, "b": .missing, "c": .added])
        #expect(!result.succeeded && result.restored.isEmpty)
    }

    @Test(.requiresMetal) func partialFailureKeepsChatQueueAndProviderHistory() throws {
        let p = try project()
        defer { p.remove() }
        let doc = try EditorDocument(url: p.url)
        let chat = doc.chat
        var message = ChatItem(kind: .user, text: "Rename both")
        message.checkpoint = chat.checkpoint()
        chat.transcript.items = [message, ChatItem(kind: .assistant, text: "Renamed both.")]
        chat.queue = [.init(text: "Queued", files: [])]
        chat.transcript.cliSession = "keep-me"
        for id in ["a", "b"] { try rename(id, in: p.store) }
        chat.recordSceneRevisions()
        let original = chat.transcript.items
        let next = try p.store.scene("b").rev + 1
        // A directory at the second snapshot path forces the real atomic write to fail.
        try FileManager.default.createDirectory(at: p.store.historyFile("b", next), withIntermediateDirectories: true)
        let sent = chat.commitInlineEdit(message, newText: "Replacement")
        #expect(!sent && !chat.running && chat.task == nil)
        #expect(chat.queue.first?.text == "Queued")
        #expect(chat.transcript.cliSession == "keep-me")
        #expect(chat.transcript.items.starts(with: original))
        let failure = try #require(chat.transcript.items.last)
        #expect(failure.kind == .error)
        #expect(failure.text.contains("Restored scenes: a."))
        #expect(failure.text.contains("b: save failed"))
        #expect(chat.persistence.retryAndFlush())
        let persisted = try #require(ChatTranscript.load(chat.id, project: p.url))
        #expect(persisted.items.starts(with: original))
        try p.store.reload()
        #expect(p.store.scenes["a"] == doc.scene)
        #expect(doc.scene.name == nil)
        #expect(p.store.scenes["b"]?.name == "Edited b")
    }

    @Test(.requiresMetal) func protectsUnsavedChangesAfterTheTurn() throws {
        let p = try project()
        defer { p.remove() }
        let doc = try EditorDocument(url: p.url)
        let before = try #require(doc.chatCheckpoint())
        try rename("a", in: p.store)
        let after = p.store.scenes.mapValues(\.rev)
        doc.poll()
        doc.edit { $0.name = "Manual" }
        let result = doc.revertChat(to: before, through: after)
        #expect(result.outcomes["a"] == .diverged)
        #expect(doc.scene.name == "Manual")
        try p.store.reload()
        #expect(p.store.scenes["a"] == doc.scene)
    }

    @Test(.requiresMetal) func missingProjectCannotPassAsAnUnchangedCheckpoint() throws {
        let p = try project()
        defer { p.remove() }
        let doc = try EditorDocument(url: p.url)
        let before = try #require(doc.chatCheckpoint())
        try FileManager.default.removeItem(at: p.url)
        let result = doc.revertChat(to: before, through: before)
        #expect(!result.succeeded && result.restored.isEmpty)
        #expect(result.error != nil)
    }

    @Test func legacyCheckpointCannotEraseChat() throws {
        let p = try project()
        defer { p.remove() }
        let chat = ChatController(project: p.url)
        var message = ChatItem(kind: .user, text: "Older request")
        message.checkpoint = ["a": 1, "b": 1]
        chat.transcript.items = [message, ChatItem(kind: .assistant, text: "Reply")]
        chat.revert = { _, _ in
            Issue.record("Missing end checkpoint must prevent writes"); return .unavailable
        }
        chat.revertTurn(message)
        #expect(chat.transcript.items.last?.kind == .error)
        #expect(!chat.commitInlineEdit(message, newText: "Replacement"))
        #expect(chat.transcript.items[1].text == "Reply")
        #expect(chat.persistence.retryAndFlush())
    }
}
