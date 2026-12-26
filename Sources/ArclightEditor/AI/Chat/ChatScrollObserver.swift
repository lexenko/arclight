import AppKit
import SwiftUI

@Observable final class ChatScrollController {
    weak var scrollView: NSScrollView?
    private(set) var isPinned = true
    var holdingPrompt = false

    func setPinned(_ pinned: Bool) {
        holdingPrompt = false
        isPinned = pinned
    }

    func pinAndScroll(animated: Bool) {
        setPinned(true)
        scrollToBottom(animated: animated)
    }

    private var followPending = false
    private var jumping = false

    // AppKit may report several intermediate sizes during one SwiftUI layout.
    // Read the final geometry once, and let a scroll gesture cancel the follow.
    func scheduleFollow() {
        guard isPinned, !holdingPrompt, !jumping, !followPending else { return }
        followPending = true
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.followPending = false
            if self.isPinned, !self.jumping { self.scrollToBottom(animated: false) }
        }
    }

    // Use the same constrained coordinate to recognize the bottom and to reach it.
    static func bottom(in sv: NSScrollView, document doc: NSView) -> CGPoint {
        let clip = sv.contentView
        var proposed = clip.bounds
        proposed.origin.y =
            clip.isFlipped
            ? doc.frame.maxY + sv.contentInsets.bottom - proposed.height
            : doc.frame.minY - sv.contentInsets.bottom
        return clip.constrainBoundsRect(proposed).origin
    }

    static func tolerance(in sv: NSScrollView) -> CGFloat {
        0.5 / (sv.window?.backingScaleFactor ?? 1)
    }

    private func scrollToBottom(animated: Bool) {
        guard !holdingPrompt, let sv = scrollView, let doc = sv.documentView else { return }
        let clip = sv.contentView
        let target = Self.bottom(in: sv, document: doc)
        guard abs(clip.bounds.minY - target.y) > Self.tolerance(in: sv) else { return }
        if animated && !Motion.reduce {
            // A jump animates toward a fixed point. Wait for it to finish before
            // catching up to new rows, otherwise it can scroll back to a stale end.
            jumping = true
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = 0.18
                clip.animator().setBoundsOrigin(target)
            } completionHandler: { [weak self] in
                self?.jumping = false
                self?.scheduleFollow()
            }
            sv.reflectScrolledClipView(clip)
        } else {
            clip.scroll(to: target)
            sv.reflectScrolledClipView(clip)
        }
    }
}

struct ChatScrollObserver: NSViewRepresentable {
    let controller: ChatScrollController

    func makeNSView(context: Context) -> ObserverView {
        let v = ObserverView()
        v.controller = controller
        return v
    }

    func updateNSView(_ v: ObserverView, context: Context) {
        v.controller = controller
    }

    final class ObserverView: NSView {
        weak var controller: ChatScrollController?
        private var tokens: [NSObjectProtocol] = []
        private var lastDocHeight: CGFloat = 0
        private var lastClipHeight: CGFloat = 0
        private var lastOrigin: CGFloat = 0

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            detach()
            guard window != nil else { return }
            DispatchQueue.main.async { [weak self] in self?.attach() }
        }

        private func attach() {
            detach()
            guard let sv = enclosingScrollView, let doc = sv.documentView else { return }
            // Keep a trackpad flick from revealing empty space past the final reply.
            sv.verticalScrollElasticity = .none
            controller?.scrollView = sv
            lastDocHeight = doc.frame.height
            let clip = sv.contentView
            lastClipHeight = clip.bounds.height
            lastOrigin = clip.bounds.minY
            controller?.scheduleFollow()
            clip.postsBoundsChangedNotifications = true
            doc.postsFrameChangedNotifications = true
            let nc = NotificationCenter.default
            // Wheel and keyboard scrolls need not send a matching start/end pair.
            // Follow the position they actually reach, even during momentum.
            tokens.append(
                nc.addObserver(forName: NSScrollView.didLiveScrollNotification, object: sv, queue: .main) {
                    [weak self] _ in self?.evaluatePosition(userScrolled: true)
                })
            tokens.append(
                nc.addObserver(forName: NSView.boundsDidChangeNotification, object: clip, queue: .main) {
                    [weak self] _ in
                    self?.evaluatePosition()
                })
            tokens.append(
                nc.addObserver(forName: NSView.frameDidChangeNotification, object: doc, queue: .main) {
                    [weak self] _ in
                    self?.evaluatePosition()
                })
        }

        private func evaluatePosition(userScrolled: Bool = false) {
            guard let sv = enclosingScrollView, let doc = sv.documentView, let controller else { return }
            let clip = sv.contentView
            let sign: CGFloat = clip.isFlipped ? 1 : -1
            let y = clip.bounds.minY
            let movement = (y - lastOrigin) * sign
            let resized = abs(doc.frame.height - lastDocHeight) > 0.5 || abs(clip.bounds.height - lastClipHeight) > 0.5
            lastOrigin = y
            lastDocHeight = doc.frame.height
            lastClipHeight = clip.bounds.height

            // Document growth changes the gap, not the reader's intent. Only moving
            // away pauses follow. Arriving at the edge by hand always resumes it.
            let remaining = (ChatScrollController.bottom(in: sv, document: doc).y - y) * sign
            // HostingClipView reports an animated origin and its pixel-aligned
            // correction separately. A subpixel correction isn't a scroll up.
            let tolerance = ChatScrollController.tolerance(in: sv)
            if userScrolled || (!resized && !controller.holdingPrompt && abs(movement) > tolerance) {
                if remaining <= tolerance {
                    controller.setPinned(true)
                } else if movement < -tolerance || (userScrolled && controller.holdingPrompt) {
                    controller.setPinned(false)
                }
            }
            if resized { controller.scheduleFollow() }
        }

        private func detach() {
            for t in tokens { NotificationCenter.default.removeObserver(t) }
            tokens.removeAll()
            controller?.scrollView = nil
        }

        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        deinit { detach() }
    }
}
