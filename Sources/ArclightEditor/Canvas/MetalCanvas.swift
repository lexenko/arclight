import ArclightCore
import MetalKit
import SwiftUI

struct MetalCanvas: NSViewRepresentable {
    let doc: EditorDocument
    var pixelSize: CGSize = .zero
    var overview: ProjectPlayback?

    private static let maxPixels: CGFloat = 8192

    static func drawableSize(
        for points: CGSize, backing: CGFloat = NSScreen.main?.backingScaleFactor ?? 2, playing scene: CGSize? = nil
    ) -> CGSize {
        let w = points.width * backing, h = points.height * backing
        var k = min(1, maxPixels / max(w, h, 1))
        if let scene, scene.width > 1 { k = min(k, scene.width / max(w, 1)) }
        return CGSize(width: max(1, (w * k).rounded()), height: max(1, (h * k).rounded()))
    }

    func makeCoordinator() -> Coordinator { Coordinator(doc: doc) }

    func makeNSView(context: Context) -> MTKView {
        let v = MTKView(frame: .zero, device: doc.renderer.device)
        v.colorPixelFormat = Renderer.outFormat
        v.framebufferOnly = true
        v.clearColor = MetalCanvas.clearColor
        v.preferredFramesPerSecond = 60
        v.delegate = context.coordinator
        v.isPaused = true
        v.enableSetNeedsDisplay = true
        v.autoResizeDrawable = false
        v.layerContentsPlacement = .scaleAxesIndependently
        if pixelSize.width > 1 { v.drawableSize = pixelSize }
        context.coordinator.observeTheme(v)
        doc.redrawViewer = { [weak v] in v?.needsDisplay = true }
        return v
    }

    static var clearColor: MTLClearColor {
        let c = NSColor(UI.bg).usingColorSpace(.sRGB) ?? .black
        return MTLClearColor(
            red: Double(c.redComponent), green: Double(c.greenComponent), blue: Double(c.blueComponent), alpha: 1)
    }

    func updateNSView(_ v: MTKView, context: Context) {
        _ = (doc.momentPicture, doc.project, doc.time, doc.soloIds)
        context.coordinator.doc = doc
        context.coordinator.overview = overview
        let playing = overview?.playing ?? doc.playing
        if !playing { _ = overview?.time }
        v.clearColor = Self.clearColor
        if pixelSize.width > 1, v.drawableSize != pixelSize { v.drawableSize = pixelSize; v.needsDisplay = true }
        let fps = min(60, max(12, Int((overview?.timeline.fps ?? doc.fps).rounded())))
        if v.preferredFramesPerSecond != fps { v.preferredFramesPerSecond = fps }
        v.isPaused = !playing
        v.enableSetNeedsDisplay = !playing
        if !playing { v.needsDisplay = true }
    }

    final class Coordinator: NSObject, MTKViewDelegate {
        var doc: EditorDocument
        var overview: ProjectPlayback?
        private var themeToken: NSObjectProtocol?
        init(doc: EditorDocument) { self.doc = doc }
        deinit { if let t = themeToken { NotificationCenter.default.removeObserver(t) } }

        func observeTheme(_ v: MTKView) {
            themeToken = NotificationCenter.default.addObserver(forName: .appThemeChanged, object: nil, queue: .main) {
                [weak v] _ in
                guard let v else { return }
                v.clearColor = MetalCanvas.clearColor
                v.needsDisplay = true
            }
        }

        func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) { view.needsDisplay = true }

        func draw(in view: MTKView) {
            overview?.advance()
            let scene = overview?.active ?? doc.momentPicture
            let t =
                overview.map { Double($0.shot.local) / $0.timeline.fps } ?? (doc.playing ? doc.tick() : doc.viewTime)
            guard let drawable = view.currentDrawable, let cb = doc.renderer.queue.makeCommandBuffer() else { return }
            if overview?.playing ?? doc.playing {
                doc.renderer.prepareUpcomingImages(scene: scene, assets: doc.assets, time: t)
            }
            doc.renderer.draft = true
            doc.renderer.only = overview != nil || doc.soloIds.isEmpty ? nil : doc.soloIds
            doc.renderer.encodePreview(
                scene: scene, project: overview?.project ?? doc.project, assets: doc.assets, time: t,
                drawable: drawable.texture, resolution: 1, commandBuffer: cb)
            cb.present(drawable)
            cb.commit()
        }
    }
}
