import Foundation
import Testing

@testable import ArclightCore
@testable import ArclightEditor

@MainActor @Suite(.serialized) struct ChatFocusTests {
    @Test func assistantHeadersRespectTurnsAcrossToolCallsAndNotices() {
        let items = [
            ChatItem(id: "u1", kind: .user, text: "First request"),
            ChatItem(id: "a1", kind: .assistant, text: "Starting."),
            ChatItem(kind: .tool, text: "", tool: "scene_get", ok: true),
            ChatItem(id: "a2", kind: .assistant, text: "Working."),
            ChatItem(kind: .notice, text: "Review complete"),
            ChatItem(id: "a3", kind: .assistant, text: "Done."),
            ChatItem(id: "u2", kind: .user, text: "Another request"),
            ChatItem(id: "a4", kind: .assistant, text: "Second response."),
        ]
        var first = ChatTurn(item: "u1", backend: .codex, model: "first", started: Date())
        first.finished = Date()
        let second = ChatTurn(item: "u2", backend: .cli, model: "second", started: Date())
        let lines = ChatLine.lines(items, turns: [first, second], running: true)
        #expect(lines.filter(\.author).map(\.id) == ["a1", "a4"])
        #expect(lines.filter(\.endsTurn).map(\.id) == ["a3"])
        #expect(lines.filter(\.isReply).compactMap(\.model) == ["first", "first", "first", "second"])
        #expect(lines.count == items.count)
    }

    @Test func grantsRemainVisibleAndRevocableAcrossTheFirstReply() throws {
        let box = try TempProject()
        defer { box.remove() }
        ChatSettings.withOverrideURL(box.url.appendingPathComponent("chat-settings.json")) {
            ChatSettings.backend = .codex
            let chat = ChatController(project: box.url)
            chat.transcript.firstCut = true
            #expect(chat.canPrepareFirstReply)
            #expect(chat.listeningAccess == nil)
            chat.firstCutPermissions.audioReview = true
            chat.firstCutPermissions.generatedImages = true
            #expect(chat.listeningAccess == .reply)
            chat.revokeChatAudio()
            #expect(chat.firstCutPermissions.generatedImages)
            #expect(chat.listeningAccess == nil)
            chat.preparedAudio = .current(.codex)
            #expect(chat.listeningAccess == .chat)
            chat.running = true
            chat.audioChatGrant = UUID()
            chat.preparedAudio = nil
            #expect(!chat.canPrepareFirstReply)
            #expect(chat.listeningAccess == .chat)
            chat.revokeChatAudio()
            #expect(chat.listeningAccess == nil)
            #expect(chat.running)
            chat.running = false
            chat.transcript.items.append(ChatItem(kind: .user, text: "One"))
            #expect(!chat.canPrepareFirstReply)
        }
    }

    @Test func currentProviderAlwaysOpensInItsOwnGroup() {
        for kind: ChatBackendKind in [.cli, .codex, .antigravity, .hermes, .opencode, .gemini] {
            #expect(ChatProviderGroup(kind) == .apps)
        }
        for kind: ChatBackendKind in [.openAI, .openRouter, .api, .gateway] {
            #expect(ChatProviderGroup(kind) == .cloud)
        }
        for kind: ChatBackendKind in [.compatible, .ollama, .lmStudio, .llamaCpp] {
            #expect(ChatProviderGroup(kind) == .servers)
        }
    }
}
