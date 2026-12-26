import AppKit
import ArclightCore
import SwiftUI

struct BoardOverlay: View {
    let doc: EditorDocument
    let vp: ViewportState
    let origin: CGPoint
    let scale: CGFloat
    @State private var dragging: String?
    @State private var drag: CGSize = .zero

    var body: some View {
        let rects = doc.boardRects()
        let open = doc.target.artboardId
        ZStack(alignment: .topLeading) {
            ForEach(rects, id: \.artboard.id) { item in
                let off = dragging == item.artboard.id ? drag : .zero
                let r = viewRect(item.rect).offsetBy(dx: off.width, dy: off.height)
                if item.artboard.id != open {
                    Button {
                        openArtboard(item.artboard.id)
                    } label: {
                        BoardTile(doc: doc, artboard: item.artboard, pixelWidth: r.width)
                            .frame(width: r.width, height: r.height)
                            .overlay(Rectangle().stroke(UI.border, lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                    .position(x: r.midX, y: r.midY)
                    .help("Click to edit \(item.artboard.name ?? item.artboard.id)")
                    .cursor(.pointingHand)
                }
                BoardLabel(
                    artboard: item.artboard, open: item.artboard.id == open, scale: scale, doc: doc, vp: vp,
                    onDrag: { d in
                        dragging = item.artboard.id; drag = d
                    },
                    onEnd: {
                        dragging = nil; drag = .zero
                    },
                    onOpen: { openArtboard(item.artboard.id) }
                )
                .position(x: r.minX, y: r.minY - 11)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private func viewRect(_ r: CGRect) -> CGRect {
        CGRect(
            x: origin.x + r.minX * scale, y: origin.y + r.minY * scale, width: r.width * scale,
            height: r.height * scale)
    }

    private func openArtboard(_ id: String) {
        guard let p = doc.target.thumbnailId else { return }
        if let r = doc.boardRects().first(where: { $0.artboard.id == id })?.rect {
            let s = vp.scale, cs = doc.canvasSize
            let p2 = CGSize(
                width: vp.pan.width + (r.midX - cs.width / 2) * s, height: vp.pan.height + (r.midY - cs.height / 2) * s)
            DispatchQueue.main.async { vp.setPan(p2) }
        }
        doc.open(thumbnail: p, artboard: id)
    }

}

private struct BoardLabel: View {
    let artboard: Artboard
    let open: Bool
    let scale: CGFloat
    let doc: EditorDocument
    let vp: ViewportState
    let onDrag: (CGSize) -> Void
    let onEnd: () -> Void
    let onOpen: () -> Void
    @State private var press = PressTracker()

    var body: some View {
        Text("\(artboard.name ?? artboard.id)  \(String(artboard.width))×\(String(artboard.height))")
            .font(.system(size: 10.5, weight: open ? .semibold : .regular))
            .foregroundStyle(open ? UI.text : UI.dim)
            .lineLimit(1).fixedSize()
            .padding(.vertical, 2)
            .contentShape(Rectangle())
            .modifier(LeadingAnchor())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { g in
                        if !press.isPressed { press.begin() }
                        if press.update(g.translation) { onDrag(g.translation) }
                    }
                    .onEnded { g in
                        if press.end() {
                            if !open { onOpen() }
                        } else {
                            let d = CGSize(width: g.translation.width / scale, height: g.translation.height / scale)
                            let wasOpen = open
                            onEnd()
                            doc.moveArtboard(artboard.id, by: d)
                            if wasOpen {
                                vp.setPan(
                                    CGSize(
                                        width: vp.pan.width + g.translation.width,
                                        height: vp.pan.height + g.translation.height))
                            }
                        }
                    }
            )
            .cursor(.openHand)
            .help("Drag to move this artboard · click to edit it")
    }
}

private struct LeadingAnchor: ViewModifier {
    @State private var w: CGFloat = 0
    func body(content: Content) -> some View {
        content
            .background(
                GeometryReader { g in
                    Color.clear.onAppear { w = g.size.width }.onChange(of: g.size.width) { _, v in w = v }
                }
            )
            .offset(x: w / 2)
    }
}

struct BoardTile: View {
    let doc: EditorDocument
    let artboard: Artboard
    let pixelWidth: CGFloat
    @State private var image: CGImage?

    var body: some View {
        let width = Self.bucket(pixelWidth * 2, max: artboard.width)
        let scene = artboard.asScene(thumbnail: doc.target.thumbnailId ?? "", rev: doc.openThumbnail?.rev ?? 0)
        ZStack {
            Rectangle().fill(UI.panel)
            if let image { Image(decorative: image, scale: 1).resizable().interpolation(.high) }
        }
        .task(id: TileKey(scene: scene, width: width, theme: doc.project.theme, variant: doc.project.activeVariant)) {
            image = await LibraryThumbs.shared.scene(scene, project: doc.project, projectURL: doc.url, width: width)
        }
    }

    static func bucket(_ w: CGFloat, max m: Int) -> Int {
        for b in [256, 512, 1024, 2048] where CGFloat(b) >= w { return min(b, m) }
        return min(2048, m)
    }
}

struct FeedThumbnail: View {
    let doc: EditorDocument
    @State private var image: CGImage?
    @Preference(Pref.feedThumbnail) private var on = false

    var body: some View {
        let scene = doc.scene
        VStack(alignment: .leading, spacing: 5) {
            HStack {
                Text("FEED SIZE").font(.system(size: 9, weight: .bold)).tracking(0.5).foregroundStyle(UI.dim)
                Spacer()
                Button {
                    on = false
                } label: {
                    Image(systemName: "xmark").font(.system(size: 8, weight: .bold)).foregroundStyle(UI.dim)
                }
                .buttonStyle(.plain).cursor(.pointingHand).help("Hide the feed-size preview")
            }
            HStack(alignment: .top, spacing: 8) {
                tile(width: 246, dark: true)
                tile(width: 168, dark: false)
            }
        }
        .padding(8)
        .background(RoundedRectangle(cornerRadius: 9).fill(UI.panel.opacity(0.96)))
        .overlay(RoundedRectangle(cornerRadius: 9).stroke(UI.border))
        .task(id: FeedKey(scene: scene, theme: doc.project.theme, variant: doc.project.activeVariant)) {
            try? await Task.sleep(nanoseconds: 250_000_000)
            guard !Task.isCancelled else { return }
            image = doc.preview(scene, time: 0, width: 492).map { FeedMock.badge($0) }
        }
    }

    private func tile(width: CGFloat, dark: Bool) -> some View {
        let h = width * doc.canvasSize.height / max(doc.canvasSize.width, 1)
        return VStack(alignment: .leading, spacing: 4) {
            Group {
                if let image { Image(decorative: image, scale: 1).resizable().interpolation(.high) } else { UI.bg }
            }
            .frame(width: width, height: h).clipShape(RoundedRectangle(cornerRadius: width > 200 ? 8 : 5))
            RoundedRectangle(cornerRadius: 2).fill(dark ? Color.white.opacity(0.75) : Color.black.opacity(0.7))
                .frame(width: width * 0.8, height: 6)
            RoundedRectangle(cornerRadius: 2).fill(dark ? Color.white.opacity(0.35) : Color.black.opacity(0.3))
                .frame(width: width * 0.5, height: 5)
        }
        .padding(6)
        .background(RoundedRectangle(cornerRadius: 7).fill(dark ? Color(white: 0.06) : Color(white: 0.97)))
    }
}

private struct TileKey: Equatable {
    let scene: Scene; let width: Int; let theme: [String: JSONValue]; let variant: LanguageVariant?
}
private struct FeedKey: Equatable { let scene: Scene; let theme: [String: JSONValue]; let variant: LanguageVariant? }
