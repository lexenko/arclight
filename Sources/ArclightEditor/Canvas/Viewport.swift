import ArclightCore
import SwiftUI

struct ViewportView: View {
    let doc: EditorDocument
    @State private var vp = ViewportState()
    @State private var hint = true
    @State private var dropTarget = false
    @Preference(Pref.leftVisible) private var leftVisible = true
    @Preference(Pref.rulers) private var rulers = false
    @Preference(Pref.feedThumbnail) private var feedThumbnail = false

    var body: some View {
        GeometryReader { geo in canvasContent(geo: geo) }
            .clipped()
            .background(UI.bg)
            .overlay { if dropTarget { DropTargetHint().allowsHitTesting(false) } }
            .onDrop(of: [.fileURL], isTargeted: $dropTarget) { providers, location in drop(providers, at: location) }
            .overlay(alignment: .top) { topOverlays }
            .overlay(alignment: .bottom) { bottomOverlays }
            .overlay(alignment: .bottomLeading) {
                if Pref.panelEnabled && !doc.cinema && (doc.viewerOnly || !leftVisible) {
                    AILauncher(doc: doc, compact: true).padding(10)
                        .padding(.leading, rulers ? CanvasRulers.thickness : 0)
                }
            }
            .overlay(alignment: .bottomTrailing) {
                if doc.isThumbnail && feedThumbnail && !doc.cinema && !doc.isEmptyWorkspace {
                    FeedThumbnail(doc: doc).padding(.trailing, 12).padding(.bottom, 60)
                }
            }
            .onChange(of: doc.cinema) { _, on in if on { hint = true } }
            .onChange(of: doc.scene.id) { old, new in
                if doc.isThumbnail, Self.page(old) != nil, Self.page(old) == Self.page(new) { return }
                vp.fit()
            }
            .onReceive(NotificationCenter.default.publisher(for: .boardCommand)) { handleBoardCommand($0) }
            .onAppear { vp.events.install(doc: doc, vp: vp) }
            .onDisappear { vp.events.remove() }
    }

    private func canvasContent(geo: GeometryProxy) -> some View {
        let cs = doc.canvasSize
        let pad: CGFloat = doc.cinema ? 0 : (rulers ? 24 + CanvasRulers.thickness : 24)
        let fit = ViewZoom.fit(canvas: cs, view: geo.size, pad: pad)
        let s = doc.cinema ? fit : (vp.zoom ?? fit)
        let pan = doc.cinema ? .zero : vp.pan
        let size = CGSize(width: cs.width * s, height: cs.height * s)
        let board = doc.isThumbnail && !doc.cinema
        let _ = vp.setBoard(board ? doc.boardRects().map(\.rect).reduce(nil) { $0?.union($1) ?? $1 } : nil)
        let origin = CGPoint(
            x: geo.size.width / 2 + pan.width - size.width / 2,
            y: geo.size.height / 2 + pan.height - size.height / 2)
        return ZStack {
            ViewportAnchor(vp: vp)
            UI.bg.contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 0).onEnded { g in
                        guard ClickSlop.distance(g.translation) < ClickSlop.fastSlop else { return }
                        endEditing(); doc.multiSelection = []; doc.selection = nil
                    })
            if board { BoardOverlay(doc: doc, vp: vp, origin: origin, scale: s) }
            ZStack {
                MetalCanvas(
                    doc: doc, pixelSize: MetalCanvas.drawableSize(for: size, playing: doc.playing ? cs : nil))
                if !doc.cinema {
                    GuidesOverlay(canvas: cs, scale: s, thumbnail: doc.isThumbnail)
                    GizmoOverlay(doc: doc, vp: vp, scale: s)
                    FlashOverlay(doc: doc, scale: s)
                    if doc.isThumbnail, let m = doc.marquee { MarqueeOverlay(rect: m, scale: s) }
                    if doc.isThumbnail && doc.tool.capturesCanvas {
                        ThumbnailToolOverlay(doc: doc, vp: vp, scale: s)
                    }
                }
            }
            .frame(width: size.width, height: size.height)
            .overlay(Rectangle().stroke(doc.cinema ? .clear : UI.border, lineWidth: 1))
            .position(x: geo.size.width / 2 + pan.width, y: geo.size.height / 2 + pan.height)
            if board && doc.tool == .hand { HandPanOverlay(vp: vp) }
            if rulers && !doc.cinema { CanvasRulers(vp: vp) }
        }
        .onAppear { sync(geo.size, cs, pad) }
        .onChange(of: geo.size) { _, v in sync(v, cs, pad) }
        .onChange(of: cs) { _, v in sync(geo.size, v, pad) }
        .onChange(of: pad) { _, v in sync(geo.size, cs, v) }
    }

    @ViewBuilder
    private var topOverlays: some View {
        if !doc.cinema {
            ViewerChrome(doc: doc, vp: vp)
                .padding(.top, rulers ? CanvasRulers.thickness : 0)
                .padding(.leading, rulers ? CanvasRulers.thickness : 0)
        }
        if let t = doc.toast {
            Text(t).font(UI.small).foregroundStyle(UI.onAccent).lineLimit(2).multilineTextAlignment(.center)
                .padding(.horizontal, 10).padding(.vertical, 5)
                .background(Capsule().fill(UI.accent)).padding(.top, 44).padding(.horizontal, 16)
                .transition(.opacity).allowsHitTesting(false)
        }
    }

    @ViewBuilder
    private var bottomOverlays: some View {
        if doc.isPastEnd && !doc.cinema {
            Text("Past the end — showing the last frame").font(UI.small).foregroundStyle(UI.text)
                .padding(.horizontal, 10).padding(.vertical, 4)
                .background(Capsule().fill(UI.panel.opacity(0.92))).overlay(Capsule().stroke(UI.border))
                .padding(.bottom, 12).allowsHitTesting(false)
        }
        if doc.cinema && hint {
            Text("Space play · J K L shuttle · ← → frames · Esc exit").font(UI.small).foregroundStyle(UI.dim)
                .padding(.horizontal, 12).padding(.vertical, 6).background(Capsule().fill(UI.panel.opacity(0.9)))
                .padding(.bottom, 24)
                .onAppear {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) { withMotion(UI.fade) { hint = false } }
                }
        }
        if doc.isThumbnail && !doc.cinema && !doc.isEmptyWorkspace { AIContextBar(doc: doc).padding(.bottom, 14) }
    }

    private func handleBoardCommand(_ n: Notification) {
        guard (n.object as? EditorDocument) === doc,
            let c = (n.userInfo?["cmd"] as? String).flatMap(BoardCommand.init)
        else { return }
        switch c {
        case .actualSize: vp.setScale(1)
        case .fitAll: vp.fitBoard()
        case .fitArtboard: vp.fit()
        case .zoomIn: vp.zoom(by: 1.25, at: nil)
        case .zoomOut: vp.zoom(by: 0.8, at: nil)
        }
    }

    static func page(_ sceneId: String) -> String? {
        sceneId.range(of: "~").map { String(sceneId[..<$0.lowerBound]) }.flatMap { $0.isEmpty ? nil : $0 }
    }

    private func sync(_ view: CGSize, _ canvas: CGSize, _ pad: CGFloat) {
        vp.viewSize = view; vp.canvas = canvas; vp.pad = pad
    }

    private func drop(_ providers: [NSItemProvider], at location: CGPoint) -> Bool {
        let c = vp.canvasPoint(location)
        let group = DispatchGroup()
        var urls: [Int: URL] = [:]
        let lock = NSLock()
        for (i, p) in providers.enumerated() where p.canLoadObject(ofClass: URL.self) {
            group.enter()
            _ = p.loadObject(ofClass: URL.self) { u, _ in
                if let u, u.isFileURL { lock.lock(); urls[i] = u; lock.unlock() }
                group.leave()
            }
        }
        group.notify(queue: .main) {
            let list = urls.keys.sorted().compactMap { urls[$0] }
            if !list.isEmpty { doc.dropFiles(list, at: c) }
        }
        return true
    }
}

private struct DropTargetHint: View {
    var body: some View {
        ZStack {
            Rectangle().fill(UI.accent.opacity(0.06))
            Rectangle().strokeBorder(UI.accent, style: StrokeStyle(lineWidth: 1.5, dash: [6, 4]))
            Text("Drop to add video, images, audio or fonts").font(UI.small).foregroundStyle(UI.onAccent)
                .padding(.horizontal, 10).padding(.vertical, 5).background(Capsule().fill(UI.accent))
        }
        .padding(6)
    }
}
