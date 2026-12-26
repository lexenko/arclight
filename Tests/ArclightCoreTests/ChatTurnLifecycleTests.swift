import Foundation
import Testing

@testable import ArclightCore
@testable import ArclightEditor

@MainActor @Suite(.serialized) struct ChatTurnLifecycleTests {
    private final class Reply: ChatBackend {
        let events: [ChatEvent]
        let error: Error?
        var history: [JSONValue] { [["role": "assistant", "content": "reply"]] }
        var cliSession: String? { "existing-session" }

        init(_ events: [ChatEvent], error: Error?) {
            self.events = events
            self.error = error
        }

        func send(
            _ text: String, attachments: [ChatAttachment], context: String?,
            onEvent: @escaping @Sendable (ChatEvent) -> Void
        ) async throws {
            events.forEach(onEvent)
            if let error { throw error }
        }

        func close() {}
    }

    private func finish(
        _ project: URL, events: [ChatEvent], error: Error? = nil, queuedAnswer: Bool = false
    ) async throws -> ChatController {
        let chat = ChatSettings.withOverrideURL(project.appendingPathComponent("test-settings.json")) {
            ChatSettings.backend = .cli
            let chat = ChatController(project: project)
            let connection = BackendConnection.cli(path: "/usr/bin/false", model: .opus)
            chat.backend = Reply(events, error: error)
            chat.backendConfig = BackendSetup(connection: connection, kind: .cli, transcript: chat.transcript).identity
            chat.note = { ChatEditorNote(text: "Current frame", hasArtwork: false, blankMotionProject: false) }
            chat.transcript.items.append(ChatItem(id: "user", kind: .user, text: "Test"))
            chat.run("Test", answering: "user", connection: connection)
            if queuedAnswer {
                let choice = ChatChoice(id: "card", stage: .brief, question: "Ready?")
                chat.transcript.apply(.choice(choice))
                chat.answer(choice, picked: [], comment: "Edit")
            }
            return chat
        }
        let task = try #require(chat.task)
        await task.value
        // Include the controller's final main-queue pass and the durable write.
        await withCheckedContinuation { continuation in
            DispatchQueue.main.async { continuation.resume() }
        }
        #expect(!chat.running && !chat.stopping && chat.task == nil)
        #expect(chat.editorApproval == nil && chat.approvalReply == nil)
        #expect(chat.pendingChoiceReply == nil)
        #expect(chat.persistence.retryAndFlush())
        return chat
    }

    @Test func lastEventIsDrainedBeforeMarkingContextAsSent() async throws {
        let project = try TempProject()
        defer { project.remove() }
        let hold = ReviewHold(stage: .look, reason: .unavailable, draft: nil, feedback: "Interrupted")
        let chat = try await finish(project.url, events: [.reviewHeld(hold)])
        #expect(chat.transcript.pendingReview?.reason == .unavailable)
        #expect(chat.sentContext == nil)
        #expect(chat.transcript.turns.last?.outcome == .done)
    }

    @Test func finalBatchClosesUnfinishedActionsAndKeepsTheChoiceAvailableOnDisk() async throws {
        let project = try TempProject()
        defer { project.remove() }
        let events: [ChatEvent] = [
            .toolStart(id: "incomplete", name: "read", input: ""),
            .toolStart(id: "complete", name: "inspect", input: ""),
            .toolEnd(id: "complete", ok: true, summary: "OK", image: nil),
            .approval(.init(id: "consent", tool: "read", detail: "", options: [])),
            .choice(.init(id: "question", stage: .brief, question: "Ready?")),
        ]
        let chat = try await finish(project.url, events: events)
        #expect(chat.sentContext != nil)
        let saved = try #require(ChatTranscript.load(chat.id, project: project.url))
        #expect(saved.items.map(\.ok) == [nil, false, true, false, nil])
        #expect(saved.pendingApproval == nil && saved.pendingChoice?.id == "question")
        #expect(saved.history == chat.backend?.history)
        #expect(saved.turns.last?.outcome == .done)
    }

    @Test func cancellingOrFailingRestoresAnUnsentAnswerAndDiscardsBackendState() async throws {
        for error: Error in [
            CancellationError(), URLError(.cancelled), ChatAPIError.http(429, "Rate limit"), MCPClientError.closed,
        ] {
            let project = try TempProject()
            defer { project.remove() }
            let chat = try await finish(project.url, events: [.thinking("Check")], error: error, queuedAnswer: true)
            let saved = try #require(ChatTranscript.load(chat.id, project: project.url))
            let stopped = error is CancellationError || (error as? URLError)?.code == .cancelled
            #expect(saved.turns.last?.outcome == (stopped ? .stopped : .failed))
            #expect(saved.pendingChoice?.id == "card")
            #expect(saved.items.last?.kind == (stopped ? .notice : .error))
            #expect(
                chat.backend == nil && chat.sentContext == nil
                    && chat.limitedBackend == (error is ChatAPIError ? .cli : nil))
            #expect(chat.audioChatGrant == nil && chat.allowedListening == nil)
        }
    }
}
