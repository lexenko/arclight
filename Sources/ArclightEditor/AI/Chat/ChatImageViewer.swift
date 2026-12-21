import SwiftUI

struct ChatToolImage: View {
    let image: NSImage
    let title: String
    let maxHeight: CGFloat
    var file: URL?
    @State private var hover = false

    var body: some View {
        Button {
            ChatImageWindowController.open(image, title: title)
        } label: {
            Image(nsImage: image).resizable().scaledToFit().frame(maxHeight: maxHeight)
                .clipShape(RoundedRectangle(cornerRadius: 5))
                .overlay(RoundedRectangle(cornerRadius: 5).stroke(hover ? UI.accent : UI.border))
                .overlay(alignment: .topTrailing) {
                    if hover {
                        Image(systemName: "arrow.up.right.square")
                            .font(.system(size: 13, weight: .medium)).foregroundStyle(.white)
                            .padding(5).background(.black.opacity(0.7), in: RoundedRectangle(cornerRadius: 5))
                            .padding(5).allowsHitTesting(false)
                    }
                }
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain).cursor(.pointingHand).onHover { hover = $0 }
        .accessibilityLabel("Open \(title) in a new window")
        .help("Open image in a new window")
        .contextMenu {
            Button("Open in New Window") { ChatImageWindowController.open(image, title: title) }
            Button("Open Full Screen") { ChatImageWindowController.open(image, title: title, fullScreen: true) }
            if let file {
                Divider()
                Button("Open in Default App") { NSWorkspace.shared.open(file) }
                Button("Copy filename") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(file.lastPathComponent, forType: .string)
                }
            }
        }
    }
}

final class ChatImageWindowController: NSWindowController, NSWindowDelegate {
    // A render can outlive its chat row, and two revisions can be compared side by side.
    private static var viewers: Set<ChatImageWindowController> = []

    static func open(_ image: NSImage, title: String, fullScreen: Bool = false) {
        let viewer = ChatImageWindowController(image: image, title: title)
        viewers.insert(viewer)
        viewer.showWindow(nil)
        if fullScreen { viewer.window?.toggleFullScreen(nil) }
    }

    init(image: NSImage, title: String) {
        let screen = NSApp.keyWindow?.screen ?? NSScreen.main
        let area = screen?.visibleFrame.size ?? CGSize(width: 1280, height: 800)
        let limit = CGSize(width: min(1120, area.width * 0.8), height: min(840, area.height * 0.8))
        let fit = ViewZoom.fit(canvas: image.size, view: limit, pad: 0)
        let size = CGSize(width: max(360, image.size.width * fit), height: max(220, image.size.height * fit + 40))
        let w = NSWindow(
            contentRect: NSRect(origin: .zero, size: size),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered, defer: false)
        super.init(window: w)
        w.delegate = self
        w.tabbingMode = .disallowed
        w.collectionBehavior.insert(.fullScreenPrimary)
        w.title = title
        let content = ChatImageViewer(
            image: image,
            toggleFullScreen: { [weak w] in w?.toggleFullScreen(nil) },
            escape: { [weak w] in
                guard let w else { return }
                if w.styleMask.contains(.fullScreen) { w.toggleFullScreen(nil) } else { w.performClose(nil) }
            })
        AppWindows.configure(w, content: content.themedRoot())
        w.titleVisibility = .visible
        w.contentMinSize = NSSize(width: 360, height: 220)
        w.center()
    }

    required init?(coder: NSCoder) { fatalError() }

    func windowWillClose(_ notification: Notification) {
        Self.viewers.remove(self)
    }
}

private struct ChatImageViewer: View {
    let image: NSImage
    let toggleFullScreen: () -> Void
    let escape: () -> Void
    @State private var viewport = ChatImageTransform()
    @GestureState private var gesture: ChatImageTransform?

    var body: some View {
        GeometryReader { proxy in
            let size = CGSize(width: proxy.size.width, height: max(0, proxy.size.height - 40))
            let displayed = gesture ?? viewport
            let scale = ViewZoom.fit(canvas: image.size, view: size, pad: 0) * displayed.zoom
            VStack(spacing: 0) {
                Image(nsImage: image).resizable()
                    .frame(width: image.size.width * scale, height: image.size.height * scale)
                    .offset(displayed.pan)
                    .frame(width: size.width, height: size.height)
                    .clipped().contentShape(Rectangle())
                    .cursor(displayed.zoom > 1 ? .openHand : .arrow)
                    .onTapGesture(count: 2, perform: toggleFullScreen)
                    .gesture(
                        MagnifyGesture()
                            .updating($gesture) { value, state, _ in
                                state = viewport.adjusted(
                                    image.size, in: size, by: value.magnification, at: value.startAnchor)
                            }
                            .onEnded {
                                viewport = viewport.adjusted(
                                    image.size, in: size, by: $0.magnification, at: $0.startAnchor)
                            }
                    )
                    .gesture(
                        DragGesture()
                            .updating($gesture) { value, state, _ in
                                state = viewport.adjusted(image.size, in: size, drag: value.translation)
                            }
                            .onEnded { viewport = viewport.adjusted(image.size, in: size, drag: $0.translation) }
                    )
                Hairline()
                controls(in: size)
            }
            .onChange(of: size) { _, new in viewport = viewport.adjusted(image.size, in: new) }
        }
        .background(UI.bg)
        .onExitCommand(perform: escape)
    }

    private func controls(in size: CGSize) -> some View {
        HStack(spacing: 6) {
            if let rep = image.representations.first, rep.pixelsWide > 0, rep.pixelsHigh > 0 {
                Text("\(rep.pixelsWide) × \(rep.pixelsHigh) px").font(UI.small).foregroundStyle(UI.label2)
            }
            Spacer(minLength: 4)
            IconButton(symbol: "minus", help: "Zoom out") {
                viewport = viewport.adjusted(image.size, in: size, by: 1 / 1.5)
            }
            .disabled(viewport.zoom <= 1).keyboardShortcut("-", modifiers: .command)
            Button("Fit") { viewport = ChatImageTransform() }
                .buttonStyle(PillButtonStyle(compact: true)).keyboardShortcut("0", modifiers: .command)
                .help("Fit image to window (⌘0)")
            IconButton(symbol: "plus", help: "Zoom in") {
                viewport = viewport.adjusted(image.size, in: size, by: 1.5)
            }
            .disabled(viewport.zoom >= ChatImageTransform.maxZoom).keyboardShortcut("=", modifiers: .command)
            Divider().frame(height: 16).padding(.horizontal, 4)
            IconButton(
                symbol: "arrow.up.left.and.arrow.down.right", help: "Toggle full screen (⌃⌘F)", action: toggleFullScreen
            )
            .accessibilityLabel("Toggle full screen")
        }
        .padding(.horizontal, 12).frame(height: 39).background(UI.panel)
    }
}

struct ChatImageTransform {
    static let maxZoom: CGFloat = 12
    var zoom: CGFloat = 1
    var pan: CGSize = .zero

    // Keep the point under the pinch stationary, without allowing an image edge past the viewport.
    func adjusted(
        _ image: CGSize, in size: CGSize, by factor: CGFloat = 1, at anchor: UnitPoint = .center, drag: CGSize = .zero
    ) -> Self {
        let next = min(Self.maxZoom, max(1, zoom * factor))
        guard next > 1 else { return Self() }
        let point = CGPoint(x: (anchor.x - 0.5) * size.width, y: (anchor.y - 0.5) * size.height)
        let offset = ViewZoom.pan(zoomingFrom: zoom, to: next, at: point, pan: pan)
        let scale = ViewZoom.fit(canvas: image, view: size, pad: 0) * next
        let x = max(0, (image.width * scale - size.width) / 2)
        let y = max(0, (image.height * scale - size.height) / 2)
        return Self(
            zoom: next,
            pan: CGSize(
                width: min(x, max(-x, offset.width + drag.width)), height: min(y, max(-y, offset.height + drag.height)))
        )
    }
}
