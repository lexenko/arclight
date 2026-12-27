import AppKit
import ArclightCore
import SwiftUI
import Testing

@testable import ArclightEditor

struct ChatScrollTests {
    private final class TranscriptView: NSView {
        override var isFlipped: Bool { true }
    }

    @Test @MainActor func jumpingToTheEndOfALongMessageDoesNotLeaveAnEmptyTail() throws {
        _ = NSApplication.shared
        let window = Offscreen.window(NSSize(width: 380, height: 350))
        defer { window.close() }
        let message = Array(repeating: "A heading\nA line of text that wraps in a narrow panel.", count: 105)
            .joined(separator: "\n\n")
        let host = Offscreen.host(
            ScrollView {
                VStack(spacing: 0) {
                    CommentText(value: CommentText.plain(message)).fixedSize(horizontal: false, vertical: true)
                    Color.clear.frame(height: 600)
                }
            }, in: window)
        window.orderFrontRegardless()
        Offscreen.pump(0.1)
        let text = try #require(Offscreen.find(CommentTextView.self, in: host))
        let scroll = try #require(text.enclosingScrollView)
        let document = try #require(scroll.documentView)
        let manager = try #require(text.textLayoutManager)
        func jumpToLastLines() {
            let end = text.convert(text.bounds, to: document).maxY
            scroll.contentView.scroll(to: NSPoint(x: 0, y: end - 160))
            scroll.reflectScrolledClipView(scroll.contentView)
            Offscreen.pump(0.05)
            // Forcing layout here would hide the bug. Allow for rounding and the extra point in sizeThatFits.
            let gap = text.bounds.height - manager.usageBoundsForTextContainer.height
            #expect(abs(gap) < 3)
        }

        jumpToLastLines()
        let original = text.bounds.height
        window.setContentSize(NSSize(width: 175, height: 350))
        Offscreen.pump(0.05)
        #expect(text.bounds.height > original)
        jumpToLastLines()
    }

    @Test @MainActor func livePreviewsFollowTheBottomUntilTheUserScrollsAway() async {
        _ = NSApplication.shared
        let size = NSSize(width: 300, height: 200)
        let window = Offscreen.window(size)
        defer { window.close() }
        let scrollView = NSScrollView(frame: NSRect(origin: .zero, size: size))
        let transcript = TranscriptView(frame: NSRect(x: 0, y: 0, width: 300, height: 600))
        scrollView.documentView = transcript
        window.contentView = scrollView

        let controller = ChatScrollController()
        let observer = ChatScrollObserver.ObserverView()
        observer.controller = controller
        transcript.addSubview(observer)

        func distanceFromBottom() -> CGFloat {
            transcript.frame.height - scrollView.documentVisibleRect.maxY
        }

        await nextMainQueueTurn()
        await nextMainQueueTurn()
        #expect(scrollView.verticalScrollElasticity == .none)
        #expect(abs(distanceFromBottom()) < 1)

        for height in [710.0, 850.0, 780.0] {
            transcript.setFrameSize(NSSize(width: 300, height: height))
        }
        await nextMainQueueTurn()
        #expect(abs(distanceFromBottom()) < 1)

        NotificationCenter.default.post(name: NSScrollView.willStartLiveScrollNotification, object: scrollView)
        scrollView.contentView.scroll(to: NSPoint(x: 0, y: 280))
        NotificationCenter.default.post(name: NSScrollView.didEndLiveScrollNotification, object: scrollView)
        #expect(!controller.isPinned)
        transcript.setFrameSize(NSSize(width: 300, height: 890))
        await nextMainQueueTurn()
        #expect(abs(scrollView.documentVisibleRect.minY - 280) < 1)

        controller.pinAndScroll(animated: false)
        #expect(abs(distanceFromBottom()) < 1)
    }

    @Test @MainActor func reachingTheEdgeByHandResumesFollowingEvenIfTheReplyGrowsBeforeMomentumEnds() async {
        _ = NSApplication.shared
        let size = NSSize(width: 318, height: 213)
        let window = Offscreen.window(size)
        defer { window.close() }
        let scroll = NSScrollView(frame: NSRect(origin: .zero, size: size))
        let transcript = TranscriptView(frame: NSRect(x: 0, y: 0, width: 318, height: 640))
        scroll.documentView = transcript
        window.contentView = scroll
        let control = ChatScrollController()
        let observer = ChatScrollObserver.ObserverView()
        observer.controller = control
        transcript.addSubview(observer)

        func begin() {
            NotificationCenter.default.post(name: NSScrollView.willStartLiveScrollNotification, object: scroll)
        }
        func end() { NotificationCenter.default.post(name: NSScrollView.didEndLiveScrollNotification, object: scroll) }
        func move(aboveEnd offset: CGFloat) {
            scroll.contentView.scroll(
                to: NSPoint(x: 0, y: transcript.frame.height - scroll.contentView.bounds.height - offset))
            scroll.reflectScrolledClipView(scroll.contentView)
        }
        func grow(_ height: CGFloat) {
            transcript.setFrameSize(NSSize(width: 318, height: transcript.frame.height + height))
        }
        func gap() -> CGFloat { transcript.frame.height - scroll.documentVisibleRect.maxY }
        await nextMainQueueTurn()
        await nextMainQueueTurn()
        #expect(abs(gap()) < 1)

        for distance: CGFloat in [2, 28, 150] {
            begin()
            move(aboveEnd: distance)
            end()
            let reading = scroll.documentVisibleRect.minY
            grow(70)
            await nextMainQueueTurn()
            #expect(!control.isPinned)
            #expect(scroll.documentVisibleRect.minY == reading)
            begin()
            move(aboveEnd: 0)
            #expect(control.isPinned)
            grow(92)
            await nextMainQueueTurn()
            #expect(abs(gap()) < 1)
            end()
            await nextMainQueueTurn()
            #expect(control.isPinned)
            #expect(abs(gap()) < 1)
            grow(36)
            await nextMainQueueTurn()
            #expect(abs(gap()) < 1)
        }

        // AppKit can send a new begin without ending the previous keyboard scroll.
        begin()
        move(aboveEnd: 140)
        begin()
        move(aboveEnd: 0)
        grow(100)
        await nextMainQueueTurn()
        #expect(control.isPinned)
        #expect(abs(gap()) < 1)

        // A choice can hold a tall prompt in view. Resuming by hand releases it.
        control.holdingPrompt = true
        move(aboveEnd: 110)
        NotificationCenter.default.post(name: NSScrollView.didLiveScrollNotification, object: scroll)
        #expect(!control.isPinned)
        move(aboveEnd: 0)
        #expect(!control.holdingPrompt)
        grow(65)
        await nextMainQueueTurn()
        #expect(control.isPinned)
        #expect(abs(gap()) < 1)

        // A discrete mouse wheel and scrollbar can move the clip view without a live phase.
        grow(18)
        move(aboveEnd: 19)
        await nextMainQueueTurn()
        #expect(!control.isPinned)
        #expect(abs(gap() - 19) < 1)
        move(aboveEnd: 0)
        grow(96)
        await nextMainQueueTurn()
        #expect(control.isPinned)
        #expect(abs(gap()) < 1)
    }

    @Test @MainActor func expandedToolCallsKeepTheirCompactHeight() {
        _ = NSApplication.shared
        let steps = [
            ChatItem(kind: .tool, text: "", tool: "scene_get"),
            ChatItem(kind: .tool, text: "", tool: "scene_apply"),
        ]
        let summary = NSHostingController(rootView: ChatWorkGroup(steps: steps, live: true).themedRoot())
        #expect(summary.sizeThatFits(in: NSSize(width: 300, height: 120)).height < 40)
        let host = NSHostingController(rootView: ChatWorkGroup(steps: steps, live: true, isOpen: true).themedRoot())
        let compact = host.sizeThatFits(in: NSSize(width: 300, height: 120))
        let tall = host.sizeThatFits(in: NSSize(width: 300, height: 700))

        #expect(compact.height >= 80)
        #expect(tall.height < 120)
        #expect(abs(tall.height - compact.height) < 1)
    }

    private func nextMainQueueTurn() async {
        await withCheckedContinuation { continuation in
            DispatchQueue.main.async { continuation.resume() }
        }
    }
}
