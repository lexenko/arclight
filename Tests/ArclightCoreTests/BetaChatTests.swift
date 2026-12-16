import AppKit
import SwiftUI
import Testing

@testable import ArclightCore
@testable import ArclightEditor

struct BetaChatTests {
    @Test func endpointPresetsAndSafety() throws {
        let paths: [(ChatBackendKind, String)] = [
            (.openRouter, "https://openrouter.ai/api/v1"), (.openAI, "https://api.openai.com/v1"),
            (.ollama, "http://127.0.0.1:11434/v1"), (.lmStudio, "http://127.0.0.1:1234/v1"),
            (.llamaCpp, "http://127.0.0.1:8080/v1"),
        ]
        for (kind, base) in paths {
            let e = try #require(ChatEndpoint(kind: kind))
            #expect(e.url?.absoluteString == base + "/chat/completions")
            #expect(!e.ready)
        }
        for base in [
            "http://remote.example.com", "https://name:pass@example.org", "https://example.org/?key=abc",
            "ftp://localhost", "http://localhost.example.com", "",
        ] {
            #expect(ChatEndpoint(kind: .compatible, base: base)?.url == nil)
        }
        let cloud = try #require(ChatEndpoint(kind: .openAI, base: "https://other.example.org/v1"))
        #expect(cloud.url?.host == "api.openai.com")
        let custom = try #require(
            ChatEndpoint(kind: .compatible, base: "https://other.example.org/v1/chat/completions/"))
        #expect(custom.url?.absoluteString == "https://other.example.org/v1/chat/completions")
        #expect(custom.destinationID != cloud.destinationID)
        #expect(!ChatEndpoint(kind: .ollama, model: "")!.ready)
        #expect(ChatEndpoint(kind: .ollama, model: "my-local-model")!.ready)
    }

    @Test @MainActor func changingServersOnlySharesASummary() throws {
        let box = try TempProject()
        defer { box.remove() }
        try ChatSettings.withOverrideURL(box.url.appendingPathComponent("chat.json")) {
            let old = try #require(ChatEndpoint(kind: .compatible, base: "https://one.example/v1", model: "one"))
            let new = try #require(ChatEndpoint(kind: .compatible, base: "https://two.example/v1", model: "two"))
            ChatSettings.backend = .compatible
            ChatSettings.saveEndpoint(old)
            ChatSettings.saveEndpoint(ChatEndpoint(kind: .ollama, model: "local")!)
            #expect(ChatSettings.endpoint(.compatible) == old)
            #expect(ChatSettings.endpoint(.ollama)?.model == "local")
            var t = ChatTranscript()
            t.history = [["role": "assistant", "content": "sensitive"]]
            t.historyDestination = old.destinationID
            let restored = try JSONDecoder().decode(ChatTranscript.self, from: JSONEncoder().encode(t))
            let chat = ChatController(project: box.url, transcript: restored)
            chat.noteBackendSwitch()
            #expect(!chat.transcript.history.isEmpty)
            ChatSettings.saveEndpoint(new)
            chat.noteBackendSwitch()
            #expect(chat.transcript.history.isEmpty)
            #expect(chat.transcript.historyDestination == new.destinationID)
        }
    }

    @Test func progressAndWorkGroupsHaveOneFooter() {
        let items = [
            ChatItem(id: "u", kind: .user, text: "question"), ChatItem(kind: .assistant, text: "Checking"),
            ChatItem(kind: .tool, text: "tool"), ChatItem(kind: .assistant, text: "Answer"),
        ]
        var turn = ChatTurn(item: "u", backend: .codex, model: "test", started: Date())
        turn.finished = Date()
        let lines = ChatLine.lines(items, turns: [turn], running: false)
        #expect(lines.filter(\.endsTurn).map(\.id) == [items.last!.id])
        #expect(ChatLine.lines(items, turns: [turn], running: true).allSatisfy { !$0.endsTurn })
    }

    @Test @MainActor func userTextIsSelectableButOnlyRepliesOfferComments() throws {
        _ = NSApplication.shared
        let box = try TempProject()
        defer { box.remove() }
        let chat = ChatSettings.withOverrideURL(box.url.appendingPathComponent("settings.json")) {
            ChatSettings.backend = .codex
            return ChatController(project: box.url)
        }
        func collect(_ view: NSView) -> [CommentTextView] {
            if let text = view as? CommentTextView { return [text] }
            return view.subviews.flatMap(collect)
        }
        let host = NSHostingView(
            rootView: VStack {
                ChatRow(item: ChatItem(kind: .user, text: "Question"))
                ChatRow(item: ChatItem(kind: .assistant, text: "Reply"))
            }.environment(\.quoteChat, chat).frame(width: 350).themedRoot())
        let window = Offscreen.window(NSSize(width: 350, height: 220))
        defer { window.close() }
        window.contentView = host
        host.layoutSubtreeIfNeeded()
        let views = collect(host)
        let mine = try #require(views.first { $0.string.contains("Question") })
        let answer = try #require(views.first { $0.string.contains("Reply") })
        #expect(mine.isSelectable && mine.comment == nil)
        #expect(answer.comment != nil)
    }
}
