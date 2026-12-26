import AppKit
import SwiftUI

enum FastPopoverEdge { case top, bottom, leading, trailing }
enum FastPopoverAlign { case leading, center, trailing }

extension View {
    func fastPopover<Content: View>(
        isPresented: Binding<Bool>,
        edge: FastPopoverEdge = .bottom,
        align: FastPopoverAlign = .leading,
        gap: CGFloat = 6, cursor: CGPoint? = nil,
        @ViewBuilder content: @escaping () -> Content
    ) -> some View {
        background(
            FastPopoverAnchor(
                isPresented: isPresented, edge: edge, align: align, gap: gap, cursor: cursor,
                content: { AnyView(content()) }
            )
        )
    }
}

extension NSWindow {
    /// A handled secondary press never reaches the outside-click monitors.
    /// Close the previous panel before presenting the next one at the cursor.
    func dismissFastPopovers() {
        for case let panel as FastPopoverPanel in childWindows ?? [] {
            panel.dismissImmediately?()
        }
    }
}

private final class FastPopoverPanel: NSPanel {
    var dismissImmediately: (() -> Void)?
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

private final class FastPopoverHostView: NSHostingView<AnyView> {
    var onSizeChange: (() -> Void)?
    private var lastReportedSize: NSSize = .zero
    override var mouseDownCanMoveWindow: Bool { false }

    override func layout() {
        super.layout()
        let fit = fittingSize
        if abs(fit.width - lastReportedSize.width) > 0.5 || abs(fit.height - lastReportedSize.height) > 0.5 {
            lastReportedSize = fit
            DispatchQueue.main.async { [weak self] in
                self?.onSizeChange?()
            }
        }
    }
}

private struct FastPopoverAnchor: NSViewRepresentable {
    @Binding var isPresented: Bool
    let edge: FastPopoverEdge
    let align: FastPopoverAlign
    let gap: CGFloat
    let cursor: CGPoint?
    let content: () -> AnyView

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> AnchorView {
        let v = AnchorView()
        context.coordinator.anchorView = v
        return v
    }

    func updateNSView(_ v: AnchorView, context: Context) {
        context.coordinator.parent = self
        context.coordinator.anchorView = v
        if isPresented {
            context.coordinator.showOrUpdate()
        } else {
            context.coordinator.hide()
        }
    }

    static func dismantleNSView(_ nsView: AnchorView, coordinator: Coordinator) {
        coordinator.teardownImmediate()
    }

    final class AnchorView: NSView {
        override func hitTest(_ point: NSPoint) -> NSView? { nil }
    }

    @MainActor
    final class Coordinator: NSObject {
        var parent: FastPopoverAnchor
        weak var anchorView: AnchorView?
        private var panel: FastPopoverPanel?
        private var host: FastPopoverHostView?
        private weak var attachedParentWindow: NSWindow?
        private var actualEdge: FastPopoverEdge = .bottom
        private var monitor: LocalEventMonitor?
        private var observers: [NSObjectProtocol] = []
        private var isShowing = false
        private var dismissToken = 0
        private var lastTargetFrame: NSRect = .zero

        init(_ p: FastPopoverAnchor) { parent = p }

        private func wrappedContent() -> AnyView {
            AnyView(
                parent.content()
                    .background(UI.panel)
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .strokeBorder(UI.border, lineWidth: 1)
                    )
                    .themedRoot()
            )
        }

        func showOrUpdate() {
            guard let anchor = anchorView, let pw = anchor.window else { return }
            if panel == nil {
                let p = FastPopoverPanel(
                    contentRect: NSRect(x: 0, y: 0, width: 100, height: 100),
                    styleMask: [.borderless, .nonactivatingPanel],
                    backing: .buffered,
                    defer: false
                )
                p.dismissImmediately = { [weak self] in
                    guard let self else { return }
                    self.teardownImmediate()
                    self.parent.isPresented = false
                }
                p.isOpaque = false
                p.backgroundColor = .clear
                p.hasShadow = true
                p.isReleasedWhenClosed = false
                p.level = .popUpMenu
                p.collectionBehavior = [.transient, .ignoresCycle]
                let h = FastPopoverHostView(rootView: wrappedContent())
                h.onSizeChange = { [weak self] in self?.repositionIfShowing() }
                p.contentView = h
                panel = p
                host = h
            } else {
                host?.rootView = wrappedContent()
            }
            guard let panel, let host else { return }
            panel.appearance = pw.appearance ?? NSApp?.appearance
            let size = measuredSize(host)
            if !isShowing {
                dismissToken += 1
                isShowing = true
                attachedParentWindow = pw
                let (target, resolvedEdge) = computeFrame(
                    size: size, anchor: screenRect(of: anchor, in: pw), edge: parent.edge, align: parent.align,
                    gap: parent.gap, visibleFrame: pw.screen?.visibleFrame ?? pw.frame
                )
                actualEdge = resolvedEdge
                lastTargetFrame = target
                panel.alphaValue = Motion.reduce ? 1 : 0
                panel.setFrame(
                    Motion.reduce ? target : shiftedStartFrame(target, edge: resolvedEdge, offset: 4), display: true)
                pw.addChildWindow(panel, ordered: .above)
                panel.orderFront(nil)
                if parent.cursor != nil { panel.makeKey() }
                installMonitors(parentWindow: pw)
                if !Motion.reduce {
                    NSAnimationContext.runAnimationGroup { ctx in
                        ctx.duration = Motion.popoverOpen
                        ctx.timingFunction = CAMediaTimingFunction(name: .easeOut)
                        panel.animator().alphaValue = 1
                        panel.animator().setFrame(target, display: true)
                    }
                }
            } else {
                applyFrame(size: size, anchor: anchor, parentWindow: pw)
            }
        }

        private func repositionIfShowing() {
            guard isShowing, let anchor = anchorView, let pw = anchor.window, let host else { return }
            applyFrame(size: measuredSize(host), anchor: anchor, parentWindow: pw)
            // A fit measured during the parent SwiftUI update can leave the content
            // centered on the initial 100 × 100 panel. Lay it out at the final size.
            host.needsLayout = true
            host.layoutSubtreeIfNeeded()
        }

        private func measuredSize(_ host: FastPopoverHostView) -> NSSize {
            host.layoutSubtreeIfNeeded()
            let fit = host.fittingSize
            return NSSize(width: max(24, ceil(fit.width)), height: max(24, ceil(fit.height)))
        }

        private func applyFrame(size: NSSize, anchor: AnchorView, parentWindow pw: NSWindow) {
            guard let panel else { return }
            let (target, _) = computeFrame(
                size: size, anchor: screenRect(of: anchor, in: pw), edge: actualEdge, align: parent.align,
                gap: parent.gap, visibleFrame: pw.screen?.visibleFrame ?? pw.frame
            )
            if abs(lastTargetFrame.width - target.width) > 0.5 || abs(lastTargetFrame.height - target.height) > 0.5
                || abs(lastTargetFrame.minX - target.minX) > 0.5 || abs(lastTargetFrame.minY - target.minY) > 0.5
            {
                lastTargetFrame = target
                panel.setFrame(target, display: true)
            }
        }

        func hide() {
            guard isShowing else { return }
            isShowing = false
            removeMonitors()
            guard let panel else { return }
            dismissToken += 1
            let token = dismissToken
            let pw = attachedParentWindow
            let wasKey = panel.isKeyWindow
            let finish: @MainActor () -> Void = { [weak self] in
                guard let self, self.dismissToken == token else { return }
                pw?.removeChildWindow(panel)
                panel.orderOut(nil)
                self.attachedParentWindow = nil
                self.panel = nil
                self.host = nil
                self.lastTargetFrame = .zero
                if wasKey, self.anchorView?.window != nil { pw?.makeKey() }
            }
            if Motion.reduce || pw == nil || !(pw?.isVisible ?? false) {
                finish()
            } else {
                NSAnimationContext.runAnimationGroup(
                    { ctx in
                        ctx.duration = Motion.popoverClose
                        ctx.timingFunction = CAMediaTimingFunction(name: .easeIn)
                        panel.animator().alphaValue = 0
                    },
                    completionHandler: {
                        DispatchQueue.main.async { finish() }
                    })
            }
        }

        func teardownImmediate() {
            isShowing = false
            dismissToken += 1
            removeMonitors()
            if let panel {
                attachedParentWindow?.removeChildWindow(panel)
                panel.orderOut(nil)
            }
            attachedParentWindow = nil
            panel = nil
            host = nil
            lastTargetFrame = .zero
        }

        private func containsPointInHierarchy(_ window: NSWindow, _ pt: NSPoint) -> Bool {
            if window.frame.contains(pt) { return true }
            return (window.childWindows ?? []).contains { containsPointInHierarchy($0, pt) }
        }

        private func installMonitors(parentWindow: NSWindow) {
            removeMonitors()
            let m = LocalEventMonitor([.leftMouseDown, .rightMouseDown, .keyDown]) { [weak self] e in
                guard let self, self.isShowing, let panel = self.panel else { return e }
                if e.type == .keyDown {
                    let editingText = (panel.firstResponder as? NSTextView)?.isEditable == true
                    if e.keyCode == 53, !editingText {
                        self.closeFromMonitor()
                        return nil
                    }
                    return e
                }
                let pt = NSEvent.mouseLocation
                if self.containsPointInHierarchy(panel, pt) {
                    return e
                }
                let onTrigger: Bool
                if let anchor = self.anchorView, let pw = self.attachedParentWindow {
                    onTrigger = self.screenRect(of: anchor, in: pw).contains(pt)
                } else {
                    onTrigger = false
                }
                self.closeFromMonitor()
                return onTrigger ? nil : e
            }
            m.install()
            monitor = m
            let nc = NotificationCenter.default
            observers.append(
                nc.addObserver(forName: NSApplication.didResignActiveNotification, object: nil, queue: .main) {
                    [weak self] _ in
                    MainActor.assumeIsolated { self?.closeFromMonitor() }
                }
            )
            observers.append(
                nc.addObserver(forName: NSWindow.willCloseNotification, object: parentWindow, queue: .main) {
                    [weak self] _ in
                    MainActor.assumeIsolated {
                        self?.teardownImmediate()
                        DispatchQueue.main.async { self?.parent.isPresented = false }
                    }
                }
            )
        }

        private func closeFromMonitor() {
            hide()
            if parent.isPresented {
                let binding = parent.$isPresented
                DispatchQueue.main.async { binding.wrappedValue = false }
            }
        }

        private func removeMonitors() {
            monitor?.remove()
            monitor = nil
            for o in observers { NotificationCenter.default.removeObserver(o) }
            observers.removeAll()
        }

        private func screenRect(of view: NSView, in window: NSWindow) -> NSRect {
            if let cursor = parent.cursor { return NSRect(origin: cursor, size: NSSize(width: 1, height: 1)) }
            return window.convertToScreen(view.convert(view.bounds, to: nil))
        }

        private func computeFrame(
            size: NSSize, anchor: NSRect, edge: FastPopoverEdge, align: FastPopoverAlign, gap: CGFloat,
            visibleFrame: NSRect
        ) -> (NSRect, FastPopoverEdge) {
            let bounds = visibleFrame.insetBy(dx: 8, dy: 8)
            var chosen = edge
            switch edge {
            case .top:
                if anchor.maxY + gap + size.height > bounds.maxY && anchor.minY - gap - size.height >= bounds.minY {
                    chosen = .bottom
                }
            case .bottom:
                if anchor.minY - gap - size.height < bounds.minY && anchor.maxY + gap + size.height <= bounds.maxY {
                    chosen = .top
                }
            case .leading:
                if anchor.minX - gap - size.width < bounds.minX && anchor.maxX + gap + size.width <= bounds.maxX {
                    chosen = .trailing
                }
            case .trailing:
                if anchor.maxX + gap + size.width > bounds.maxX && anchor.minX - gap - size.width >= bounds.minX {
                    chosen = .leading
                }
            }

            let x: CGFloat
            let y: CGFloat
            switch chosen {
            case .top:
                y = anchor.maxY + gap
                x = alignedX(size.width, anchor: anchor, align: align)
            case .bottom:
                y = anchor.minY - gap - size.height
                x = alignedX(size.width, anchor: anchor, align: align)
            case .leading:
                x = anchor.minX - gap - size.width
                y = alignedY(size.height, anchor: anchor, align: align)
            case .trailing:
                x = anchor.maxX + gap
                y = alignedY(size.height, anchor: anchor, align: align)
            }
            let cx = min(max(x, bounds.minX), max(bounds.minX, bounds.maxX - size.width))
            let cy = min(max(y, bounds.minY), max(bounds.minY, bounds.maxY - size.height))
            return (NSRect(x: round(cx), y: round(cy), width: size.width, height: size.height), chosen)
        }

        private func alignedX(_ width: CGFloat, anchor: NSRect, align: FastPopoverAlign) -> CGFloat {
            switch align {
            case .leading: return anchor.minX
            case .center: return anchor.midX - width / 2
            case .trailing: return anchor.maxX - width
            }
        }

        private func alignedY(_ height: CGFloat, anchor: NSRect, align: FastPopoverAlign) -> CGFloat {
            switch align {
            case .leading: return anchor.maxY - height
            case .center: return anchor.midY - height / 2
            case .trailing: return anchor.minY
            }
        }

        private func shiftedStartFrame(_ target: NSRect, edge: FastPopoverEdge, offset: CGFloat) -> NSRect {
            switch edge {
            case .top: return target.offsetBy(dx: 0, dy: -offset)
            case .bottom: return target.offsetBy(dx: 0, dy: offset)
            case .leading: return target.offsetBy(dx: offset, dy: 0)
            case .trailing: return target.offsetBy(dx: -offset, dy: 0)
            }
        }
    }
}
