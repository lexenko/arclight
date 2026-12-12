import AppKit
import SwiftUI

enum FastPopoverEdge { case top, bottom, leading, trailing }
enum FastPopoverAlign { case leading, center, trailing }

extension View {
    /// Custom snappy borderless popover (`NSPanel`) anchored cleanly to this view: ~90 ms open, ~60 ms close,
    /// zero AppKit `NSPopover` sluggishness, automatic edge flipping, and dynamic content-size tracking.
    func fastPopover<Content: View>(
        isPresented: Binding<Bool>,
        edge: FastPopoverEdge = .bottom,
        align: FastPopoverAlign = .leading,
        gap: CGFloat = 6,
        @ViewBuilder content: @escaping () -> Content
    ) -> some View {
        background(
            FastPopoverAnchor(
                isPresented: isPresented, edge: edge, align: align, gap: gap, content: { AnyView(content()) }
            )
        )
    }
}

private final class FastPopoverPanel: NSPanel {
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
        private var monitor: Any?
        private var observers: [NSObjectProtocol] = []
        private var isShowing = false
        private var dismissToken = 0
        private var lastTargetFrame: NSRect = .zero

        init(_ p: FastPopoverAnchor) { parent = p }

        deinit {
            if let monitor { NSEvent.removeMonitor(monitor) }
            for o in observers { NotificationCenter.default.removeObserver(o) }
        }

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
            host.layoutSubtreeIfNeeded()
            let fit = host.fittingSize
            let size = NSSize(width: max(24, ceil(fit.width)), height: max(24, ceil(fit.height)))

            if !isShowing {
                dismissToken += 1
                isShowing = true
                attachedParentWindow = pw
                let anchorScreen = screenRect(of: anchor, in: pw)
                let (target, resolvedEdge) = computeFrame(
                    size: size, anchor: anchorScreen, edge: parent.edge, align: parent.align, gap: parent.gap,
                    screen: pw.screen ?? NSScreen.main
                )
                actualEdge = resolvedEdge
                lastTargetFrame = target
                let start = shiftedStartFrame(target, edge: resolvedEdge, offset: 4)
                panel.alphaValue = Motion.reduce ? 1 : 0
                panel.setFrame(Motion.reduce ? target : start, display: true)
                pw.addChildWindow(panel, ordered: .above)
                panel.orderFront(nil)
                installMonitors(parentWindow: pw)
                if !Motion.reduce {
                    NSAnimationContext.runAnimationGroup { ctx in
                        ctx.duration = 0.09
                        ctx.timingFunction = CAMediaTimingFunction(name: .easeOut)
                        panel.animator().alphaValue = 1
                        panel.animator().setFrame(target, display: true)
                    }
                }
            } else {
                let anchorScreen = screenRect(of: anchor, in: pw)
                let (target, _) = computeFrame(
                    size: size, anchor: anchorScreen, edge: actualEdge, align: parent.align, gap: parent.gap,
                    screen: pw.screen ?? NSScreen.main
                )
                if abs(lastTargetFrame.width - target.width) > 0.5 || abs(lastTargetFrame.height - target.height) > 0.5
                    || abs(lastTargetFrame.minX - target.minX) > 0.5 || abs(lastTargetFrame.minY - target.minY) > 0.5
                {
                    lastTargetFrame = target
                    panel.setFrame(target, display: true)
                }
            }
        }

        private func repositionIfShowing() {
            guard isShowing, let anchor = anchorView, let pw = anchor.window, let panel, let host else { return }
            host.layoutSubtreeIfNeeded()
            let fit = host.fittingSize
            let size = NSSize(width: max(24, ceil(fit.width)), height: max(24, ceil(fit.height)))
            let anchorScreen = screenRect(of: anchor, in: pw)
            let (target, _) = computeFrame(
                size: size, anchor: anchorScreen, edge: actualEdge, align: parent.align, gap: parent.gap,
                screen: pw.screen ?? NSScreen.main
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
            func finish() {
                guard self.dismissToken == token else { return }
                pw?.removeChildWindow(panel)
                panel.orderOut(nil)
                self.attachedParentWindow = nil
                self.panel = nil
                self.host = nil
                self.lastTargetFrame = .zero
                if wasKey { pw?.makeKey() }
            }
            if Motion.reduce || pw == nil || !(pw?.isVisible ?? false) {
                finish()
            } else {
                NSAnimationContext.runAnimationGroup({ ctx in
                    ctx.duration = 0.06
                    ctx.timingFunction = CAMediaTimingFunction(name: .easeIn)
                    panel.animator().alphaValue = 0
                }, completionHandler: {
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
            for child in window.childWindows ?? [] {
                if containsPointInHierarchy(child, pt) { return true }
            }
            return false
        }

        private func installMonitors(parentWindow: NSWindow) {
            removeMonitors()
            monitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown, .keyDown]) {
                [weak self] e in
                guard let self, self.isShowing, let panel = self.panel else { return e }
                if e.type == .keyDown {
                    if e.keyCode == 53 {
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
            observers.append(
                nc.addObserver(forName: NSWindow.didMoveNotification, object: parentWindow, queue: .main) {
                    [weak self] _ in
                    MainActor.assumeIsolated { self?.showOrUpdate() }
                }
            )
        }

        private func closeFromMonitor() {
            hide()
            if parent.isPresented {
                DispatchQueue.main.async { [weak self] in
                    self?.parent.isPresented = false
                }
            }
        }

        private func removeMonitors() {
            if let monitor { NSEvent.removeMonitor(monitor) }
            monitor = nil
            for o in observers { NotificationCenter.default.removeObserver(o) }
            observers.removeAll()
        }

        private func screenRect(of view: NSView, in window: NSWindow) -> NSRect {
            let winRect = view.convert(view.bounds, to: nil)
            return window.convertToScreen(winRect)
        }

        private func computeFrame(
            size: NSSize, anchor: NSRect, edge: FastPopoverEdge, align: FastPopoverAlign, gap: CGFloat, screen: NSScreen?
        ) -> (NSRect, FastPopoverEdge) {
            let bounds = (screen?.visibleFrame ?? NSScreen.screens.first?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900))
                .insetBy(dx: 8, dy: 8)
            var chosen = edge
            // Auto-flip vertically or horizontally when there is more room on the opposite side.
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

            var x: CGFloat
            var y: CGFloat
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
            x = min(max(x, bounds.minX), max(bounds.minX, bounds.maxX - size.width))
            y = min(max(y, bounds.minY), max(bounds.minY, bounds.maxY - size.height))
            return (NSRect(x: round(x), y: round(y), width: size.width, height: size.height), chosen)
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

// MARK: - Reusable custom menu & checkbox primitives

struct PopoverMenuSection: View {
    let title: String
    init(_ title: String) { self.title = title }
    var body: some View {
        SmallCapsLabel(title)
            .padding(.horizontal, 8).padding(.top, 5).padding(.bottom, 2)
    }
}

struct PopoverMenuDivider: View {
    var body: some View { Hairline().padding(.vertical, 3) }
}

struct PopoverMenuRow: View {
    let title: String
    var detail: String? = nil
    var symbol: String? = nil
    var image: NSImage? = nil
    var trailing: String? = nil
    var checked: Bool = false
    var destructive: Bool = false
    var disabled: Bool = false
    var hasSubmenu: Bool = false
    let action: () -> Void
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                if let image {
                    Image(nsImage: image)
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                        .frame(width: 14, height: 14)
                        .foregroundStyle(UI.label2)
                } else if let symbol {
                    Image(systemName: symbol)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(destructive ? UI.danger : checked ? UI.accent : hover ? UI.text : UI.label2)
                        .frame(width: 14)
                } else if checked {
                    Image(systemName: "checkmark")
                        .font(.system(size: 9.5, weight: .bold))
                        .foregroundStyle(UI.accent)
                        .frame(width: 12)
                }
                VStack(alignment: .leading, spacing: 1) {
                    Text(title)
                        .font(UI.small.weight(checked ? .semibold : .regular))
                        .foregroundStyle(disabled ? UI.faint : destructive ? UI.danger : UI.text)
                        .lineLimit(1)
                    if let detail, !detail.isEmpty {
                        Text(detail)
                            .font(.system(size: 10.5))
                            .foregroundStyle(UI.dim)
                            .lineLimit(2)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                Spacer(minLength: 6)
                if let trailing, !trailing.isEmpty {
                    Text(trailing)
                        .font(.system(size: 10, design: .monospaced))
                        .foregroundStyle(UI.faint)
                }
                if hasSubmenu {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 8.5, weight: .bold))
                        .foregroundStyle(UI.faint)
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, detail == nil ? 5 : 6)
            .frame(minHeight: detail == nil ? 25 : nil)
            .background(RoundedRectangle(cornerRadius: 5).fill(hover && !disabled ? UI.hover : .clear))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(disabled)
        .cursor(disabled ? .arrow : .pointingHand)
        .onHover { hover = $0 }
    }
}

struct PopoverMenuToggle: View {
    let title: String
    @Binding var isOn: Bool
    var trailing: String? = nil
    @State private var hover = false

    var body: some View {
        Button {
            withMotion(Motion.snappy) { isOn.toggle() }
        } label: {
            HStack(spacing: 8) {
                Image(systemName: isOn ? "checkmark" : "")
                    .font(.system(size: 9.5, weight: .bold))
                    .foregroundStyle(UI.accent)
                    .frame(width: 12)
                Text(title).font(UI.small).foregroundStyle(UI.text).lineLimit(1)
                Spacer(minLength: 6)
                if let trailing, !trailing.isEmpty {
                    Text(trailing).font(.system(size: 10, design: .monospaced)).foregroundStyle(UI.faint)
                }
            }
            .padding(.horizontal, 8).frame(height: 25)
            .background(RoundedRectangle(cornerRadius: 5).fill(hover ? UI.hover : .clear))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain).cursor(.pointingHand).onHover { hover = $0 }
    }
}

/// Custom warm-accent checkbox replacing raw system-blue `.toggleStyle(.checkbox)`.
struct ThemedCheckbox<Label: View>: View {
    @Binding var isOn: Bool
    @ViewBuilder let label: Label
    @State private var hover = false

    init(isOn: Binding<Bool>, @ViewBuilder label: () -> Label) {
        _isOn = isOn
        self.label = label()
    }

    init(_ title: String, isOn: Binding<Bool>) where Label == Text {
        _isOn = isOn
        self.label = Text(title).font(UI.font).foregroundStyle(UI.text)
    }

    var body: some View {
        Button {
            withMotion(Motion.snappy) { isOn.toggle() }
        } label: {
            HStack(spacing: 7) {
                RoundedRectangle(cornerRadius: 4, style: .continuous)
                    .fill(isOn ? UI.accent : (hover ? UI.hover : UI.field))
                    .overlay(
                        RoundedRectangle(cornerRadius: 4, style: .continuous)
                            .strokeBorder(isOn ? .clear : UI.fieldBorder, lineWidth: 1)
                    )
                    .overlay {
                        if isOn {
                            Image(systemName: "checkmark")
                                .font(.system(size: 8.5, weight: .bold))
                                .foregroundStyle(UI.onAccent)
                        }
                    }
                    .frame(width: 14, height: 14)
                label
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain).cursor(.pointingHand).onHover { hover = $0 }
    }
}
