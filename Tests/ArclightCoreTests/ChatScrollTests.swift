import AppKit
import ArclightCore
import SwiftUI
import Testing

@testable import ArclightEditor

struct ChatScrollTests {
    private final class TranscriptView: NSView {
        override var isFlipped: Bool { true }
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

    @Test @MainActor func expandedToolCallsKeepTheirCompactHeight() {
        _ = NSApplication.shared
        let steps = [
            ChatItem(kind: .tool, text: "", tool: "scene_get"),
            ChatItem(kind: .tool, text: "", tool: "scene_apply"),
        ]
        let host = NSHostingController(rootView: ChatWorkGroup(steps: steps, live: true).themedRoot())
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
