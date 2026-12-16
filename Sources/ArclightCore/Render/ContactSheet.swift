import CoreGraphics
import CoreText
import Foundation
import ImageIO

public enum ContactSheet {
    /// Long edge of the inline sheet returned to the agent; the saved PNG keeps full resolution.
    public static let maxReturnEdge = 1280
    /// Cross-scene budget: at most this many scenes and this many total frames per sheet.
    public static let maxScenes = 6
    public static let maxFrames = 12
    /// Long edge of a native 1:1 pixel-inspection crop.
    public static let maxInspectionEdge = 1280

    public static func render(
        renderer: Renderer, scene: Scene, project: Project, assets: URL?,
        times: [Double], scale: Double
    ) throws -> CGImage {
        let frames = try times.map {
            try renderer.image(scene: scene, project: project, assets: assets, time: $0, scale: scale)
        }
        return try tile(frames, labels: times.map { String(format: "t=%.2fs", $0) })
    }

    /// Screen-space bounds (canvas px, top-left origin) of a node at a time, for `focus` crops.
    /// Returns nil when the node is not visible then or has no measurable 2D bounds.
    public static func nodeBounds(
        _ scene: Scene, project: Project, node id: String, time: Double, expr: ExprEngine = ExprEngine()
    ) -> CGRect? {
        let ev = Evaluator(theme: scene.theme(over: project.theme), expr: expr)
        guard let n = ev.evaluate(scene, T: time).first(where: { $0.node.id == id }) else { return nil }
        return SceneCritic.screenBounds(n, evaluator: ev)
    }

    /// High-quality downscale so the long edge is at most `maxEdge`; returns the image unchanged
    /// when it already fits. Used only for the inline return, never for the saved file.
    public static func downscaled(_ img: CGImage, maxEdge: Int) -> CGImage {
        let long = max(img.width, img.height)
        guard maxEdge > 0, long > maxEdge else { return img }
        let k = Double(maxEdge) / Double(long)
        let w = max(1, Int((Double(img.width) * k).rounded()))
        let h = max(1, Int((Double(img.height) * k).rounded()))
        guard let ctx = ImageData.context(w, h) else { return img }
        ctx.interpolationQuality = .high
        ctx.draw(img, in: CGRect(x: 0, y: 0, width: w, height: h))
        return ctx.makeImage() ?? img
    }

    public static func tile(_ frames: [CGImage], labels: [String]) throws -> CGImage {
        guard !frames.isEmpty else { throw RenderError.readback }
        let cols = frames.count <= 1 ? 1 : frames.count <= 4 ? 2 : 3
        let rows = (frames.count + cols - 1) / cols
        let gap = 4, fw = frames.map(\.width).max() ?? 1, fh = frames.map(\.height).max() ?? 1
        let W = cols * fw + (cols - 1) * gap, H = rows * fh + (rows - 1) * gap
        guard
            let ctx = CGContext(
                data: nil, width: W, height: H, bitsPerComponent: 8, bytesPerRow: 0,
                space: CGColorSpace(name: CGColorSpace.sRGB)!,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { throw RenderError.readback }
        ctx.setFillColor(CGColor(red: 0.25, green: 0.25, blue: 0.25, alpha: 1))
        ctx.fill(CGRect(x: 0, y: 0, width: W, height: H))
        let font = CTFontCreateWithName("Menlo-Bold" as CFString, max(10, CGFloat(fh) / 18), nil)
        for (i, img) in frames.enumerated() {
            let c = i % cols, r = i / cols
            let cx = c * (fw + gap), cy = H - (r + 1) * fh - r * gap
            let x = cx + (fw - img.width) / 2, y = cy + (fh - img.height) / 2
            ctx.draw(img, in: CGRect(x: x, y: y, width: img.width, height: img.height))
            let label = i < labels.count ? labels[i] : ""
            let attr = NSAttributedString(
                string: label,
                attributes: [
                    NSAttributedString.Key(kCTFontAttributeName as String): font,
                    NSAttributedString.Key(kCTForegroundColorAttributeName as String): CGColor(
                        red: 1, green: 0.85, blue: 0, alpha: 1),
                ])
            let line = CTLineCreateWithAttributedString(attr)
            let pad = CGFloat(fh) / 40
            ctx.setFillColor(CGColor(red: 0, green: 0, blue: 0, alpha: 0.6))
            let lw = CGFloat(CTLineGetTypographicBounds(line, nil, nil, nil))
            ctx.fill(CGRect(x: CGFloat(x), y: CGFloat(y), width: lw + pad * 2, height: CTFontGetSize(font) * 1.4 + pad))
            ctx.textPosition = CGPoint(x: CGFloat(x) + pad, y: CGFloat(y) + pad)
            CTLineDraw(line, ctx)
        }
        guard let out = ctx.makeImage() else { throw RenderError.readback }
        return out
    }

    public static func jpeg(_ img: CGImage, quality: Double = 0.8) -> Data? {
        let data = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(data, "public.jpeg" as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(dest, img, [kCGImageDestinationLossyCompressionQuality: quality] as CFDictionary)
        return CGImageDestinationFinalize(dest) ? data as Data : nil
    }
}
