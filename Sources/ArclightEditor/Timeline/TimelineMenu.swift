import AppKit
import SwiftUI

/// Use the same panel for timeline selectors and secondary clicks. Long lists
/// scroll inside the panel, so every clip remains reachable on small screens.
struct TimelineMenu<Content: View>: View {
    let title: String
    var symbol: String? = nil
    var stretch = false
    var align = FastPopoverAlign.leading
    @ViewBuilder let content: (@escaping () -> Void) -> Content
    @State private var open = false
    var body: some View {
        Button {
            open.toggle()
        } label: {
            if let symbol {
                Image(systemName: symbol).font(UI.small).frame(width: 22, height: 22).hitArea()
            } else {
                HStack(spacing: 6) {
                    Text(title).lineLimit(1).font(UI.small)
                    if stretch { Spacer(minLength: 0) }
                    Image(systemName: "chevron.down").font(.system(size: 9, weight: .medium))
                        .foregroundStyle(UI.dim)
                }.fieldChrome(height: 23)
            }
        }
        .buttonStyle(.plain).foregroundStyle(open ? UI.accent : UI.text)
        .accessibilityLabel(title).cursor(.pointingHand)
        .fastPopover(isPresented: $open, edge: .top, align: align) {
            TimelinePanel { content { open = false } }
        }
    }
}

struct TimelinePanel<Content: View>: View {
    @ViewBuilder let content: () -> Content
    var body: some View {
        ViewThatFits(in: .vertical) {
            VStack(alignment: .leading, spacing: 1, content: content).fixedSize(horizontal: false, vertical: true)
            ScrollView { VStack(alignment: .leading, spacing: 1, content: content) }.frame(height: 440)
        }.frame(maxHeight: 440).fixedSize(horizontal: false, vertical: true).padding(6).frame(width: 238)
    }
}

extension View {
    func timelineContext<Target, Actions: View>(
        at target: @escaping (CGPoint) -> Target?,
        @ViewBuilder actions: @escaping (Target, @escaping () -> Void) -> Actions
    ) -> some View {
        modifier(TimelineContext(target: target, actions: actions))
    }
}

private struct TimelineContext<Target, Actions: View>: ViewModifier {
    let target: (CGPoint) -> Target?
    let actions: (Target, @escaping () -> Void) -> Actions
    @State private var selection: Target?
    @State private var cursor: CGPoint?
    @State private var open = false
    func body(content: Content) -> some View {
        content.overlay {
            SecondaryClick { point, screen in
                guard let selected = target(point) else { open = false; return }
                selection = selected
                cursor = screen
                open = true
            }
        }.fastPopover(isPresented: $open, gap: 2, cursor: cursor) {
            if let selection { TimelinePanel { actions(selection) { open = false } } }
        }
    }
}

/// Resolve against the actual click, including Control-click and vertically
/// scrolled lanes. Never intercept a normal press, drag, scroll or hover.
private struct SecondaryClick: NSViewRepresentable {
    let click: (CGPoint, CGPoint) -> Void
    func makeNSView(context: Context) -> Surface { Surface() }
    func updateNSView(_ view: Surface, context: Context) { view.click = click }

    final class Surface: NSView {
        var click: ((CGPoint, CGPoint) -> Void)?
        override var isFlipped: Bool { true }
        override func hitTest(_ point: NSPoint) -> NSView? { nil }
        private lazy var monitor = LocalEventMonitor([.rightMouseDown, .leftMouseDown]) { [weak self] event in
            guard let self, let window = self.window, event.window === window,
                event.type == .rightMouseDown || event.modifierFlags.contains(.control),
                !self.isHiddenOrHasHiddenAncestor, !FloatingRegions.contains(event)
            else { return event }
            let p = self.convert(event.locationInWindow, from: nil)
            guard self.bounds.contains(p), self.visibleRect.contains(p) else { return event }
            window.dismissFastPopovers()
            self.click?(p, window.convertPoint(toScreen: event.locationInWindow))
            return nil
        }
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if window == nil { monitor.remove() } else { monitor.install() }
        }
    }
}
