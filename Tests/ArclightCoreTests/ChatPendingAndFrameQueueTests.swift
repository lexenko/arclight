import CoreGraphics
import Foundation
import Testing

@testable import ArclightCore
@testable import ArclightEditor

private func makeTestImage() -> CGImage {
    let ctx = CGContext(
        data: nil, width: 2, height: 2, bitsPerComponent: 8, bytesPerRow: 8,
        space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    return ctx.makeImage()!
}

private final class LockedBox<T>: @unchecked Sendable {
    private let lock = NSLock()
    private var value: T
    init(_ value: T) { self.value = value }
    func set(_ new: T) { lock.withLock { value = new } }
    func get() -> T { lock.withLock { value } }
}

@MainActor
private func eventually(_ timeout: TimeInterval = 2, _ condition: () -> Bool) async -> Bool {
    let end = Date().addingTimeInterval(timeout)
    while Date() < end {
        if condition() { return true }
        await withCheckedContinuation { c in
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.01) { c.resume() }
        }
    }
    return condition()
}

struct FrameQueueTests {
    @Test @MainActor func publishesSuccessfulRenders() async {
        let q = FrameQueue(delay: 0, cap: 10)
        let img = makeTestImage()
        q.enqueue("a") { img }
        #expect(await eventually { q.images["a"] != nil })
        #expect(q.failed.isEmpty)
    }

    @Test @MainActor func failedRenderIsRecordedAndRetrySucceeds() async {
        let q = FrameQueue(delay: 0, cap: 10, offMain: true)
        let img = makeTestImage()
        let attempts = LockedBox(0)
        q.enqueue("a") {
            let n = attempts.get() + 1
            attempts.set(n)
            return n == 1 ? nil : img
        }
        #expect(await eventually { q.failed.contains("a") })
        #expect(q.images["a"] == nil)
        // A failed key is not auto-retried in a spin; re-enqueue is a no-op.
        #expect(attempts.get() == 1)
        q.enqueue("a") { img }
        #expect(attempts.get() == 1)

        q.retry("a")
        #expect(await eventually { q.images["a"] != nil })
        #expect(!q.failed.contains("a"))
        #expect(attempts.get() == 2)
    }

    @Test @MainActor func cancelRemovesQueuedJob() async {
        let q = FrameQueue(delay: 0.05, cap: 10)
        let img = makeTestImage()
        var ran: [String] = []
        q.enqueue("a") {
            ran.append("a"); return img
        }
        q.enqueue("b") {
            ran.append("b"); return img
        }
        q.cancel("b")
        #expect(await eventually { q.images["a"] != nil })
        #expect(!ran.contains("b"))
        #expect(q.images["b"] == nil)
    }

    @Test @MainActor func cancelAllDropsPendingWork() async {
        let q = FrameQueue(delay: 0.05, cap: 10)
        let img = makeTestImage()
        var ran = false
        q.enqueue("a") {
            ran = true; return img
        }
        q.cancelAll()
        _ = await eventually(0.15) { false }
        #expect(!ran)
        #expect(q.images.isEmpty)
    }

    @Test @MainActor func offMainRendersAwayFromTheMainThread() async {
        let q = FrameQueue(delay: 0, cap: 10, offMain: true)
        let img = makeTestImage()
        let wasMain = LockedBox(true)
        q.enqueue("a") {
            wasMain.set(Thread.isMainThread)
            return img
        }
        #expect(await eventually { q.images["a"] != nil })
        #expect(!wasMain.get())
    }
}

@Suite(.serialized) struct ChatPendingReplyTests {
    @Test @MainActor func codexChatAudioRequiresExplicitGrantAndMatchingAuthor() throws {
        let box = try TempProject()
        defer { box.remove() }
        let chat = ChatSettings.withOverrideURL(box.url.appendingPathComponent("chat-settings.json")) {
            ChatSettings.backend = .codex
            return ChatController(project: box.url)
        }
        let codex = CodexChatBackend(
            executable: URL(fileURLWithPath: "/usr/bin/false"),
            projectPath: box.url.path, serverCommand: "unused", session: nil)
        chat.backend = codex
        chat.running = true
        let result = LockedBox<Bool?>(nil)
        func ask(_ scope: ChatApproval.ListeningScope?) -> ChatApproval? {
            result.set(nil)
            var card = ChatApproval(id: UUID().uuidString, tool: "Audio", detail: "", options: [])
            card.listeningScope = scope
            chat.presentEditorApproval(card) { result.set($0) }
            return chat.transcript.pendingApproval
        }
        let scope = ChatApproval.ListeningScope(connection: UUID(), scene: "main", author: codex.audioAuthor)
        let connection = BackendConnection.current(.codex)
        chat.preparedAudio = connection
        chat.activatePreparedAudio(for: connection)
        #expect(chat.audioChatGrant == codex.audioAuthor)
        chat.revokeChatAudio()
        #expect(chat.audioChatGrant == nil && chat.preparedAudio == nil)
        let first = try #require(ask(scope))
        #expect(first.listeningScope == nil && first.options.contains(ChatController.allowChatAudio))
        #expect(chat.audioChatGrant == nil)
        chat.resolve(first, option: ChatController.allowChatAudio)
        #expect(result.get() == true)
        #expect(ask(.init(connection: UUID(), scene: "draft", author: codex.audioAuthor)) == nil)
        #expect(result.get() == true)
        for other: ChatApproval.ListeningScope? in [
            nil, .init(connection: scope.connection, scene: "main"),
            .init(connection: UUID(), scene: "main", author: UUID()),
        ] {
            let denied = try #require(ask(other))
            #expect(!denied.options.contains(ChatController.allowChatAudio))
            chat.resolve(denied, option: nil)
            #expect(result.get() == false)
        }
        chat.audioChatGrant = nil
        let next = try #require(ask(scope))
        chat.resolve(next, option: ChatController.allowChatAudio)
        chat.stop()
        #expect(chat.audioChatGrant == nil)
    }

    @Test @MainActor func listeningGrantIsOptInBoundedAndScopedToOneConnectionAndScene() throws {
        let box = try TempProject()
        defer { box.remove() }
        let chat = ChatController(project: box.url)
        chat.running = true
        let once = ChatApproval.Option(id: "allow", name: "Allow once", kind: "allow_once")
        let scope = ChatApproval.ListeningScope(connection: UUID(), scene: "main")
        let result = LockedBox<Bool?>(nil)
        func ask(_ scope: ChatApproval.ListeningScope?) -> ChatApproval? {
            var card = ChatApproval(id: UUID().uuidString, tool: "Audio", detail: "", options: [once])
            card.listeningScope = scope
            result.set(nil)
            chat.presentEditorApproval(card) { result.set($0) }
            return chat.transcript.pendingApproval
        }
        let first = try #require(ask(scope))
        #expect(first.listeningScope == nil && first.options.contains(ChatController.allowListening))
        chat.resolve(first, option: once)
        let second = try #require(ask(scope))
        chat.resolve(second, option: ChatController.allowListening)
        for other: ChatApproval.ListeningScope? in [
            nil, .init(connection: scope.connection, scene: "other"), .init(connection: UUID(), scene: "main"),
        ] {
            let pending = try #require(ask(other))
            if other == nil { #expect(pending.options == [once]) }
            chat.resolve(pending, option: nil)
            #expect(result.get() == false)
        }
        for _ in 1..<ChatController.listeningLimit {
            #expect(ask(scope) == nil)
            #expect(result.get() == true)
        }
        let next = try #require(ask(scope))
        chat.resolve(next, option: ChatController.allowListening)
        chat.stop()
        #expect(chat.allowedListening == nil)
    }

    @Test @MainActor func firstCutConsentIsSeparateVolatileAndScoped() throws {
        let box = try TempProject()
        defer { box.remove() }
        let chat = ChatSettings.withOverrideURL(box.url.appendingPathComponent("chat-settings.json")) {
            ChatSettings.backend = .codex
            return ChatController(project: box.url)
        }
        chat.firstCut = true
        chat.running = true
        chat.transcript.cliSession = "current"
        let result = LockedBox<Bool?>(nil)
        func asks(_ session: String? = nil, _ audio: ChatApproval.ListeningScope? = nil) -> Bool {
            var card = ChatApproval(id: UUID().uuidString, tool: "Request", detail: "", options: [])
            card.imageSession = session
            card.listeningScope = audio
            result.set(nil)
            chat.presentEditorApproval(card) { result.set($0) }
            if let pending = chat.transcript.pendingApproval {
                chat.resolve(pending, option: nil)
                return true
            }
            #expect(result.get() == true)
            return false
        }
        let scope = ChatApproval.ListeningScope(connection: UUID(), scene: "main")
        #expect(asks("current"))
        #expect(asks(nil, scope))
        chat.firstCutPermissions.generatedImages = true
        #expect(!asks("current"))
        #expect(asks("other"))
        #expect(asks())
        #expect(asks(nil, scope))
        chat.firstCutPermissions.audioReview = true
        #expect(!asks(nil, scope))
        #expect(asks(nil, .init(connection: scope.connection, scene: "other")))
        for _ in 1..<ChatController.listeningLimit { #expect(!asks(nil, scope)) }
        #expect(asks(nil, scope))
        let saved = try JSONEncoder().encode(chat.transcript)
        let restored = ChatController(
            project: box.url, transcript: try JSONDecoder().decode(ChatTranscript.self, from: saved))
        #expect(restored.firstCut)
        #expect(!restored.firstCutPermissions.generatedImages && !restored.firstCutPermissions.audioReview)
        chat.stop()
        #expect(!chat.firstCutPermissions.generatedImages)
        #expect(chat.allowedListening == nil)
    }

    @Test @MainActor func imagePermissionRequiresAnExplicitChoiceAndMatchingLiveChat() throws {
        let box = try TempProject()
        defer { box.remove() }
        let chat = ChatSettings.withOverrideURL(box.url.appendingPathComponent("chat-settings.json")) {
            ChatSettings.backend = .codex
            return ChatController(project: box.url)
        }
        chat.running = true
        chat.transcript.cliSession = "session"
        let result = LockedBox<Bool?>(nil)
        let once = ChatApproval.Option(id: "allow", name: "Allow once", kind: "allow_once")
        func ask(_ session: String?) -> ChatApproval? {
            var card = ChatApproval(id: UUID().uuidString, tool: "Import", detail: "", options: [once])
            card.imageSession = session
            result.set(nil)
            chat.presentEditorApproval(card) { result.set($0) }
            return chat.transcript.pendingApproval
        }
        let first = try #require(ask("session"))
        #expect(first.imageSession == nil)
        chat.resolve(first, option: once)
        #expect(result.get() == true)
        let second = try #require(ask("session"))
        #expect(second.options.contains(ChatController.allowImages))
        chat.resolve(second, option: ChatController.allowImages)
        #expect(ask("session") == nil)
        #expect(result.get() == true)
        for other in [nil, "another"] {
            let card = try #require(ask(other))
            #expect(card.options == [once])
            chat.resolve(card, option: nil)
            #expect(result.get() == false)
        }
        chat.transcript.id = UUID().uuidString
        #expect(ask("session") != nil)
    }

    private func makeController() throws -> (ChatController, TempProject) {
        let box = try TempProject("pending-reply")
        var t = ChatTranscript()
        let choice = ChatChoice(
            id: "c1", stage: .look, question: "Which look?",
            options: [ChatChoice.Option(id: "a", title: "Warm"), ChatChoice.Option(id: "b", title: "Cool")])
        t.items.append(ChatItem(id: "u1", kind: .user, text: "Make an intro"))
        t.apply(.choice(choice))
        let ctrl = ChatSettings.withOverrideURL(box.url.appendingPathComponent("chat-settings.json")) {
            ChatSettings.backend = .codex
            return ChatController(project: box.url, transcript: t)
        }
        return (ctrl, box)
    }

    // run() is a no-op while the chat feature is off, so post() can be inspected without a backend.
    private func withChatDisabled(_ body: () -> Void) {
        let previous = Pref.store.object(forKey: Pref.chatFeature)
        Pref.store.set(false, forKey: Pref.chatFeature)
        body()
        if let previous {
            Pref.store.set(previous, forKey: Pref.chatFeature)
        } else {
            Pref.store.removeObject(forKey: Pref.chatFeature)
        }
    }

    @Test @MainActor func separateMessageDoesNotAnswerPendingChoice() throws {
        let (chat, box) = try makeController()
        defer { box.remove() }
        #expect(chat.transcript.pendingChoice?.id == "c1")
        #expect(chat.pendingItemID == "c1")

        chat.replyingToChoice = false
        withChatDisabled { chat.post("what's the status?", files: []) }

        let choiceItem = chat.transcript.items.first { $0.id == "c1" }
        #expect(choiceItem?.choice?.answer == nil)
        #expect(chat.pendingItemID == "c1")
        #expect(chat.transcript.items.last?.kind == .user)
        #expect(chat.transcript.items.last?.text == "what's the status?")
        #expect(!chat.replyingToChoice)
    }

    @Test @MainActor func explicitReplyAnswersPendingChoice() throws {
        let (chat, box) = try makeController()
        defer { box.remove() }

        chat.replyingToChoice = true
        withChatDisabled { chat.post("go with the warm one", files: []) }

        let answer = chat.transcript.items.first { $0.id == "c1" }?.choice?.answer
        #expect(answer?.typed == true)
        #expect(answer?.comment == "go with the warm one")
        #expect(!chat.replyingToChoice)
    }

    @Test func choiceLineIDMatchesItemForScrollTargeting() {
        let choice = ChatChoice(id: "c1", stage: .look, question: "Q")
        let items = [
            ChatItem(id: "u1", kind: .user, text: "hi"),
            ChatItem(id: "c1", kind: .choice, text: "Q", choice: choice),
        ]
        let lines = ChatLine.lines(items, turns: [], running: false)
        #expect(lines.contains { $0.id == "c1" })
    }
}
