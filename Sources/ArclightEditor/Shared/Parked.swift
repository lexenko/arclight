import AppKit
import SwiftUI

struct Parked<Content: View>: NSViewRepresentable {
    let parked: Bool
    @ViewBuilder let content: Content

    final class Coordinator {
        var host: NSHostingView<AnyView>?
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> NSView {
        let box = NSView()
        if !parked { show(in: box, context.coordinator) }
        return box
    }

    func updateNSView(_ box: NSView, context: Context) {
        let c = context.coordinator
        if parked {
            c.host?.removeFromSuperview()
        } else {
            show(in: box, c)
            c.host?.rootView = AnyView(content.themedRoot())
        }
    }

    private func show(in box: NSView, _ c: Coordinator) {
        let host = c.host ?? NSHostingView(rootView: AnyView(content.themedRoot()))
        host.sizingOptions = []
        c.host = host
        guard host.superview !== box else { return }
        host.frame = box.bounds
        host.autoresizingMask = [.width, .height]
        box.addSubview(host)
    }
}
