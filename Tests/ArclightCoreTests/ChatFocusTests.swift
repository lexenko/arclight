import AppKit
import SwiftUI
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
        #expect(lines.filter(\.endsTurn).compactMap { $0.reply?.text } == ["Starting.\n\nWorking.\n\nDone."])
        #expect(lines.last?.reply == nil)
        #expect(lines.filter(\.isReply).compactMap(\.model) == ["first", "first", "first", "second"])
        #expect(lines.count == items.count)
    }

    @Test func oneCopyActionForAReplySplitByToolsWithoutTurnMetadata() {
        let items = [
            ChatItem(kind: .user, text: "Can you make the last line easier to read?"),
            ChatItem(id: "start", kind: .assistant, text: "I’ll check the timing."),
            ChatItem(kind: .thinking, text: "Internal reasoning"),
            ChatItem(kind: .tool, text: "Tool output", tool: "render_frames", ok: true),
            ChatItem(kind: .approval, text: "Permission request"),
            ChatItem(kind: .assistant, text: "  \n"),
            ChatItem(id: "finish", kind: .assistant, text: "Keep the **pause**.\nThen fade."),
        ]
        let lines = ChatLine.lines(items, turns: [], running: false)
        let expected = "I’ll check the timing.\n\nKeep the **pause**.\nThen fade."
        #expect(lines.filter(\.endsTurn).map(\.id) == ["finish"])
        #expect(lines.last?.reply?.text == expected)
        #expect(lines.first { $0.id == "start" }?.reply?.text == expected)
        #expect(ChatLine.lines(items, turns: [], running: true).allSatisfy { $0.reply == nil })
    }

    @Test func copyStaysWithItsReplyAcrossTrailingWorkChoicesAndEmptyTurns() {
        let items = [
            ChatItem(id: "u1", kind: .user, text: "First"),
            ChatItem(kind: .assistant, text: "Here are the options."),
            ChatItem(id: "pick", kind: .choice, text: "Pick one"),
            ChatItem(kind: .assistant, text: "I’ll keep the first."),
            ChatItem(id: "render", kind: .tool, text: "Preview", tool: "render_frames", ok: true),
            ChatItem(id: "u2", kind: .user, text: "Second"),
            ChatItem(kind: .tool, text: "No prose", tool: "scene_get", ok: true),
            ChatItem(kind: .user, text: "Third"),
            ChatItem(kind: .assistant, text: "Last reply."),
        ]
        let turns = ["u1", "pick", "u2"].map { id in
            var turn = ChatTurn(item: id, backend: .codex, model: "model", started: Date())
            turn.finished = turn.started.addingTimeInterval(10)
            return turn
        }
        let footers = ChatLine.lines(items, turns: turns, running: false).filter(\.endsTurn)
        #expect(footers.compactMap { $0.turn?.item } == ["u1", "pick", "u2"])
        #expect(
            footers.compactMap { $0.reply?.text } == ["Here are the options.", "I’ll keep the first.", "Last reply."])
        #expect(footers.first { $0.id == "work-render" }?.reply?.text == "I’ll keep the first.")
        #expect(footers.first { $0.turn?.item == "u2" }?.reply == nil)
    }

    @Test func hoveringEitherParagraphRevealsTheSameRightAlignedCopyAction() throws {
        _ = NSApplication.shared
        let items = [
            ChatItem(kind: .assistant, text: "First"),
            ChatItem(kind: .tool, text: "Rendered a preview"),
            ChatItem(kind: .assistant, text: "Second"),
        ]
        let lines = ChatLine.lines(items, turns: [], running: false)
        let reply = try #require(lines.last?.reply)
        let hover = ChatReplyHover()
        let window = Offscreen.window(NSSize(width: 300, height: 22))
        defer { window.close() }
        var copies: [String] = []
        let footer = ChatTurnFooter(turn: nil, reply: reply, hover: hover) { copies.append($0) }
        Offscreen.host(footer, in: window)
        window.orderFrontRegardless()
        Offscreen.pump(0.1)
        click(window, at: NSPoint(x: 288, y: 11))
        #expect(copies.isEmpty)
        hover.update(true, on: lines[0])
        #expect(hover.replyID == reply.id)
        hover.update(true, on: lines[2])
        hover.update(false, on: lines[0])
        #expect(hover.replyID == reply.id)
        Offscreen.pump(0.2)
        click(window, at: NSPoint(x: 12, y: 11))
        #expect(copies.isEmpty)
        click(window, at: NSPoint(x: 288, y: 11))
        #expect(copies == ["First\n\nSecond"])
        hover.update(false, on: lines[2])
        #expect(hover.replyID == nil)
    }

    @Test func openingAndUpdatingPlanStepsKeepsTheTranscriptInPlace() throws {
        _ = NSApplication.shared
        let box = try TempProject()
        defer { box.remove() }
        let chat = ChatSettings.withOverrideURL(box.url.appendingPathComponent("settings.json")) {
            ChatController(project: box.url)
        }
        chat.running = true
        chat.transcript.plan = ChatPlan(
            goal: "Review", steps: [.init(title: "Draft", status: .active), .init(title: "Review")])
        let window = Offscreen.window(NSSize(width: 344, height: 420))
        defer {
            window.dismissFastPopovers()
            window.close()
        }
        let host = Offscreen.host(
            VStack(spacing: 0) {
                ChatProgress(chat: chat)
                CommentText(value: CommentText.plain("First visible message"))
                Spacer()
            }, in: window)
        window.orderFrontRegardless()
        Offscreen.pump(0.1)
        let text = try #require(Offscreen.find(CommentTextView.self, in: host))
        let start = text.convert(text.bounds, to: host)
        click(window, at: NSPoint(x: 320, y: 405))
        #expect(window.childWindows?.filter(\.isVisible).count == 1)
        #expect(text.convert(text.bounds, to: host) == start)
        chat.transcript.plan?.steps.append(.init(title: "Export"))
        Offscreen.pump(0.1)
        #expect(text.convert(text.bounds, to: host) == start)
        window.dismissFastPopovers()
        Offscreen.pump(0.1)
        #expect(text.convert(text.bounds, to: host) == start)
    }

    private func click(_ window: NSWindow, at point: NSPoint) {
        let mouse = SyntheticMouse(window)
        mouse.send(.leftMouseDown, point, after: 0.02, clickCount: 1)
        mouse.send(.leftMouseUp, point, after: 0.04, clickCount: 1)
        Offscreen.pump(0.1)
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
