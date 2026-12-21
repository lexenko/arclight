import AppKit
import ArclightCore
import SwiftUI
import Testing

@testable import ArclightEditor

@Suite(.serialized) struct ChatBriefAndSpeedTests {
    private let delta = String(repeating: "a", count: 40)

    @Test func ignoresStartupAndAWholeMessageInOneEvent() {
        var rate = ChatStreamRate()
        rate.record(.text(String(repeating: "a", count: 4096)), at: 30)
        #expect(rate.live(at: 30) == nil)
        #expect(rate.average == nil)
        for i in 1...4 {
            rate.record(.text(delta), at: 30 + Double(i) / 4)
        }
        #expect(rate.live(at: 31) == 40)
        #expect(rate.average == 40)
        #expect(rate.live(at: 33) == nil)
        rate.record(.text(delta), at: 42)
        #expect(rate.live(at: 42) == nil)
        #expect(rate.average == 40)
    }

    @Test func toolsAndChoiceCannotDiluteOrDisplayAnOldEstimate() {
        var rate = ChatStreamRate()
        for i in 0...4 { rate.record(.text(delta), at: Double(i) / 4) }
        #expect(rate.live(at: 1) == 40)
        rate.record(.toolStart(id: "a", name: "read", input: "{}"), at: 1.1)
        rate.record(.toolStart(id: "b", name: "read", input: "{}"), at: 1.2)
        rate.record(.toolEnd(id: "a", ok: true, summary: "", image: nil), at: 10)
        for i in 0...4 { rate.record(.thinking(delta), at: 10 + Double(i) / 4) }
        #expect(rate.live(at: 11) == nil)
        rate.record(.toolEnd(id: "b", ok: true, summary: "", image: nil), at: 35)
        for i in 0...4 { rate.record(.text(delta + delta), at: 50 + Double(i) / 4) }
        #expect(rate.live(at: 51) == 80)
        rate.record(.choice(ChatChoice(id: "brief", stage: .brief, question: "Ready?")), at: 51.1)
        #expect(rate.live(at: 51.1) == nil)
        #expect(rate.average == 60)
    }

    @Test func rollingWindowAndContentBoundaries() {
        var rate = ChatStreamRate()
        for i in 0...4 { rate.record(.thinking(delta), at: Double(i) / 4) }
        #expect(rate.live(at: 1) == 40)
        rate.record(.text(delta), at: 1.25)
        #expect(rate.live(at: 1.25) == nil)
        for i in 6...10 { rate.record(.text(delta), at: Double(i) / 4) }
        for i in 11...30 { rate.record(.text(delta + delta), at: Double(i) / 4) }
        #expect(rate.live(at: 7.5) == 80)
        rate.record(.usage(ChatUsage(scope: .occupancy)), at: 7.6)
        #expect(rate.live(at: 7.6) == 80)
        rate.record(.usage(ChatUsage(scope: .request)), at: 7.7)
        #expect(rate.live(at: 7.7) == nil)
    }

    @Test func realModelTimeTakesPriorityOverTheStreamEstimate() {
        var turn = ChatTurn(item: nil, backend: .codex, model: nil, started: Date())
        turn.finished = turn.started.addingTimeInterval(120)
        turn.tokens = ChatTokens(input: 9000, output: 120)
        #expect(turn.tokensPerSecond == nil)
        turn.estimatedSpeed = 42
        #expect(turn.tokensPerSecond == 42)
        turn.modelTime = 2
        #expect(turn.tokensPerSecond == 60)
    }

    @Test @MainActor func briefAndRegularTextHaveSeparateSpacingAndKeepInlineFormatting() throws {
        let blocks = ChatMarkdown.blocks("**Concept** First line\nSecond line\n\n**Delivery** Third line")
        let normal = ChatMarkdown.proseAttributedString(blocks, live: false)
        let brief = ChatMarkdown.proseAttributedString(blocks, live: false, brief: true)
        #expect(brief.string == "Concept First line\nSecond line\nDelivery Third line")
        #expect(normal.string.contains("\n\n"))
        let style = try #require(brief.attribute(.paragraphStyle, at: 0, effectiveRange: nil) as? NSParagraphStyle)
        #expect(style.paragraphSpacing > style.lineSpacing && style.lineSpacing > 0)
        let label = try #require(brief.attribute(.font, at: 0, effectiveRange: nil) as? NSFont)
        let body = try #require(brief.attribute(.font, at: 9, effectiveRange: nil) as? NSFont)
        #expect(label != body && body.pointSize >= 13)
    }

    @Test @MainActor func waitingForChoiceOverridesFinishingButAllowsSeparateFollowups() throws {
        let box = try TempProject()
        defer { box.remove() }
        let chat = ChatSettings.withOverrideURL(box.url.appendingPathComponent("chat-settings.json")) {
            ChatSettings.backend = .codex
            return ChatController(project: box.url)
        }
        chat.replay([.choice(ChatChoice(id: "c", stage: .brief, question: "Ready?"))])
        #expect(chat.running && chat.waitingForChoice)
        #expect(chat.status == .waiting && chat.activity == nil && chat.liveTokensPerSecond == nil)
        var message = ChatItem(kind: .user, text: "One more question")
        message.preservesChoice = true
        chat.transcript.items.append(message)
        #expect(chat.transcript.pendingChoice != nil)
        #expect(!chat.waitingForChoice && chat.status == .running)
    }

    @Test @MainActor func choiceBannerFitsANarrowPanelWithoutTheQuestion() {
        _ = NSApplication.shared
        for stage in ChatChoice.Stage.allCases {
            for replying in [false, true] {
                let choice = ChatChoice(
                    id: "c", stage: stage, question: String(repeating: "A very long question ", count: 20))
                let view = ChoiceBanner(choice: choice, replying: replying, toggle: {}, show: {})
                let host = NSHostingView(rootView: view.frame(width: 296).fixedSize(horizontal: false, vertical: true))
                #expect(host.fittingSize.width <= 296)
                #expect(host.fittingSize.height <= 32)
            }
        }
    }
}
