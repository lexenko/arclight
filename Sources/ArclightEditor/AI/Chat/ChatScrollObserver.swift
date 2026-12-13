import AppKit
import ArclightCore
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

    func scrollToBottom(animated: Bool) {
        guard !isLiveScrolling, let sv = scrollView, let doc = sv.documentView else { return }
        let docH = doc.frame.height
        let visH = sv.contentView.bounds.height
        let insets = sv.contentInsets
        let targetY: CGFloat =
            doc.isFlipped
            ? max(-insets.top, docH + insets.bottom - visH)
            : -insets.bottom
        let pt = NSPoint(x: 0, y: targetY)
        if animated {
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = 0.18
                sv.contentView.animator().setBoundsOrigin(pt)
            }
            sv.reflectScrolledClipView(sv.contentView)
        } else {
            sv.contentView.setBoundsOrigin(pt)
            sv.reflectScrolledClipView(sv.contentView)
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

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            detach()
            guard window != nil else { return }
            DispatchQueue.main.async { [weak self] in self?.attach() }
        }

        private func attach() {
            detach()
            guard let sv = enclosingScrollView, let doc = sv.documentView else { return }
            controller?.scrollView = sv
            lastDocHeight = doc.frame.height
            let clip = sv.contentView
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
                    self?.evaluatePosition(fromScroll: true)
                })
            tokens.append(
                nc.addObserver(forName: NSView.boundsDidChangeNotification, object: clip, queue: .main) {
                    [weak self] _ in
                    self?.evaluatePosition(fromScroll: true)
                })
            tokens.append(
                nc.addObserver(forName: NSView.frameDidChangeNotification, object: doc, queue: .main) {
                    [weak self] _ in
                    self?.handleDocResize()
                })
        }

        private func handleDocResize() {
            guard let sv = enclosingScrollView, let doc = sv.documentView else { return }
            let docH = doc.frame.height
            let grew = abs(docH - lastDocHeight) > 0.5
            lastDocHeight = docH
            if grew, controller?.isPinned ?? true, !(controller?.isLiveScrolling ?? false) {
                controller?.scrollToBottom(animated: false)
                return
            }
            evaluatePosition(fromScroll: false)
        }

        private func evaluatePosition(fromScroll: Bool) {
            guard let sv = enclosingScrollView, let doc = sv.documentView else { return }
            let visible = sv.contentView.documentVisibleRect
            let docH = doc.frame.height
            let docSizeChanged = abs(docH - lastDocHeight) > 1
            let wasPinned = controller?.isPinned ?? true
            if docSizeChanged && wasPinned && !(controller?.isLiveScrolling ?? false) {
                lastDocHeight = docH
                controller?.scrollToBottom(animated: false)
                return
            }
            lastDocHeight = docH
            let distFromBottom: CGFloat
            if docH <= visible.height + 1 {
                distFromBottom = 0
            } else if doc.isFlipped {
                distFromBottom = max(0, docH - visible.maxY)
            } else {
                distFromBottom = max(0, visible.minY)
            }
            let atBottom = distFromBottom <= 44
            if !atBottom && wasPinned && !fromScroll && !(controller?.isLiveScrolling ?? false) {
                return
            }
            if atBottom != wasPinned {
                controller?.setPinned(atBottom)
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
