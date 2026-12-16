import AppKit
import SwiftUI

final class ChatScrollController {
    weak var scrollView: NSScrollView?
    private(set) var isLiveScrolling = false
    private(set) var isPinned = true

    func updateLiveScrolling(_ live: Bool) {
        isLiveScrolling = live
    }

    func setPinned(_ pinned: Bool) {
        isPinned = pinned
    }

    func pinAndScroll(animated: Bool) {
        isPinned = true
        scrollToBottom(animated: animated)
    }

    private var followPending = false

    // AppKit may report several intermediate sizes during one SwiftUI layout.
    // Read the final geometry once, and let a scroll gesture cancel the follow.
    func scheduleFollow() {
        guard isPinned, !isLiveScrolling, !followPending else { return }
        followPending = true
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.followPending = false
            if self.isPinned { self.scrollToBottom(animated: false) }
        }
    }

    private func scrollToBottom(animated: Bool) {
        guard !isLiveScrolling, let sv = scrollView, let doc = sv.documentView else { return }
        let clip = sv.contentView
        var proposed = clip.bounds
        proposed.origin.y =
            clip.isFlipped
            ? doc.frame.maxY + sv.contentInsets.bottom - proposed.height
            : doc.frame.minY - sv.contentInsets.bottom
        let target = clip.constrainBoundsRect(proposed).origin
        guard abs(clip.bounds.minY - target.y) > 0.5 else { return }
        if animated {
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = 0.18
                clip.animator().setBoundsOrigin(target)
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
    let onAtBottomChanged: (Bool) -> Void

    func makeNSView(context: Context) -> ObserverView {
        let v = ObserverView()
        v.controller = controller
        v.onAtBottomChanged = onAtBottomChanged
        return v
    }

    func updateNSView(_ v: ObserverView, context: Context) {
        v.controller = controller
        v.onAtBottomChanged = onAtBottomChanged
    }

    final class ObserverView: NSView {
        weak var controller: ChatScrollController?
        var onAtBottomChanged: (Bool) -> Void = { _ in }
        private var tokens: [NSObjectProtocol] = []
        private var lastDocHeight: CGFloat = 0
        private var lastClipHeight: CGFloat = 0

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
            controller?.scheduleFollow()
            clip.postsBoundsChangedNotifications = true
            doc.postsFrameChangedNotifications = true
            let nc = NotificationCenter.default
            tokens.append(
                nc.addObserver(forName: NSScrollView.willStartLiveScrollNotification, object: sv, queue: .main) {
                    [weak self] _ in
                    self?.controller?.updateLiveScrolling(true)
                })
            tokens.append(
                nc.addObserver(forName: NSScrollView.didEndLiveScrollNotification, object: sv, queue: .main) {
                    [weak self] _ in
                    self?.controller?.updateLiveScrolling(false)
                    self?.evaluatePosition()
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

        private func evaluatePosition() {
            guard let sv = enclosingScrollView, let doc = sv.documentView, let controller else { return }
            let visible = sv.contentView.documentVisibleRect
            let docH = doc.frame.height
            let clipH = sv.contentView.bounds.height
            let resized = abs(docH - lastDocHeight) > 0.5 || abs(clipH - lastClipHeight) > 0.5
            lastDocHeight = docH
            lastClipHeight = clipH
            if resized && controller.isPinned && !controller.isLiveScrolling {
                controller.scheduleFollow()
                return
            }
            let distFromBottom: CGFloat
            if docH <= visible.height + 1 {
                distFromBottom = 0
            } else if doc.isFlipped {
                distFromBottom = max(0, docH - visible.maxY)
            } else {
                distFromBottom = max(0, visible.minY)
            }
            let atBottom = distFromBottom <= 44
            if atBottom != controller.isPinned {
                controller.setPinned(atBottom)
                let cb = onAtBottomChanged
                DispatchQueue.main.async { cb(atBottom) }
            }
        }

        private func detach() {
            for t in tokens { NotificationCenter.default.removeObserver(t) }
            tokens.removeAll()
        }

        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        deinit { detach() }
    }
}
