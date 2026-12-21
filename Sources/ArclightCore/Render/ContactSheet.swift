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

    /// Visible canvas bounds for a native focus crop. Groups include their measurable 2D descendants.
    public static func nodeBounds(
        _ scene: Scene, project: Project, assets: URL? = nil, node id: String, time: Double,
        expr: ExprEngine = ExprEngine()
    ) -> CGRect? {
        let ev = Evaluator(theme: scene.theme(over: project.theme), expr: expr)
        ev.variant = project.activeVariant
        ev.fps = scene.fps ?? project.fps
        let overlay = ev.evaluate(scene, T: time).filter { !$0.is3D && $0.opacity > 0.0001 }
        let masks = Renderer.maskAndClipBases(overlay).masks
        let byId = Dictionary(overlay.map { ($0.node.id, $0) }, uniquingKeysWith: { first, _ in first })
        guard let target = byId[id], !masks.contains(id) else { return nil }
        let parents = Dictionary(scene.nodes.map { ($0.id, $0.parent) }, uniquingKeysWith: { first, _ in first })
        let (w, h) = project.size(for: scene)
        let canvas = CGRect(x: 0, y: 0, width: w, height: h)
        var imageSizes: [String: CGSize?] = [:]
        var measured: [String: CGRect] = [:]
        func rawBounds(_ n: EvalNode) -> CGRect? {
            if let r = measured[n.node.id] { return r }
            guard let r = inspectionBounds(n, evaluator: ev, assets: assets, cache: &imageSizes),
                r.minX.isFinite, r.minY.isFinite, r.maxX.isFinite, r.maxY.isFinite
            else { return nil }
            measured[n.node.id] = r
            return r
        }
        func visibleBounds(_ n: EvalNode) -> CGRect? {
            guard let r = rawBounds(n) else { return nil }
            var visible = r.intersection(canvas)
            guard !masks.isEmpty else { return visible.isEmpty ? nil : visible }

            // Each precomposed group clips its descendants and defines the mask lookup scope inside it.
            var layers = [n]
            var parent = n.node.parent
            for _ in 0..<64 {
                guard let id = parent, let p = byId[id] else { break }
                if Renderer.groupNeedsPrecomp(p) { layers.append(p) }
                parent = p.node.parent
            }
            for (index, layer) in layers.enumerated() {
                guard let spec = layer.props["mask"], spec["invert"]?.bool != true,
                    let maskID = spec["node"]?.string, let mask = byId[maskID]
                else { continue }
                if index + 1 < layers.count,
                    !Renderer.isUnder(mask, ancestor: layers[index + 1].node.id, parentOf: parents)
                {
                    continue
                }
                // The renderer draws the mask in isolation. Its own mask chain is never followed.
                if let bounds = rawBounds(mask) { visible = visible.intersection(bounds) }
            }
            return visible.isEmpty ? nil : visible
        }
        guard target.node.type == "group" else { return visibleBounds(target) }
        var result = CGRect.null
        for n in overlay where n.node.type != "group" && !masks.contains(n.node.id) {
            guard Renderer.isUnder(n, ancestor: id, parentOf: parents), let r = visibleBounds(n) else { continue }
            result = result.union(r)
        }
        return result.isNull ? nil : result
    }

    /// Ink bounds in canvas coordinates. A small preview can magnify a short line
    /// from the rendered pixels without changing the typography in the scene.
    package static func textBounds(_ scene: Scene, project: Project, time: Double) -> [CGRect] {
        let ev = Evaluator(theme: scene.theme(over: project.theme))
        ev.variant = project.activeVariant
        ev.fps = scene.fps ?? project.fps
        let overlay = ev.evaluate(scene, T: time).filter { !$0.is3D && $0.opacity > 0.0001 }
        let masks = Renderer.maskAndClipBases(overlay).masks
        let (w, h) = project.size(for: scene)
        let canvas = CGRect(x: 0, y: 0, width: w, height: h)
        return overlay.compactMap { n in
            guard n.node.type == "text", !masks.contains(n.node.id) else { return nil }
            // The layout box describes the settled line. During a reveal the
            // actual glyphs may still be transparent or outside that box.
            if let reveal = n.props["reveal"]?.object {
                let layout = TextLayoutInput(n, evaluator: ev).layout()
                let count = layout.unitCount[reveal["by"]?.string ?? "char"] ?? 1
                let delay = reveal["delay"]?.double ?? 0
                let duration = max(reveal["duration"]?.double ?? 0.6, 0.001)
                let stagger = max(0, reveal["stagger"]?.double ?? 0.03)
                guard n.t >= delay + duration + Double(max(0, count - 1)) * stagger else { return nil }
            }
            guard let bounds = SceneCritic.screenBounds(n, evaluator: ev),
                !bounds.isEmpty, canvas.contains(bounds)
            else { return nil }
            return bounds
        }
    }

    // Resolve project artwork only for the requested crop. The layout critic keeps its fast estimates.
    private static func inspectionBounds(
        _ n: EvalNode, evaluator ev: Evaluator, assets: URL?, cache: inout [String: CGSize?]
    ) -> CGRect? {
        let size: CGSize
        switch n.node.type {
        case "symbol":
            let id = n.str("symbol", Schema.defaultSymbol)
            guard let sprite = Symbols.sprite(id, project: assets?.deletingLastPathComponent()) else { return nil }
            size = SymbolRasterCache.extent(sprite, size: n.num("size", 200))
        case "image":
            if let assets, let geometry = SceneCritic.imageGeometry(n, assets: assets, cache: &cache) {
                guard geometry.sampled.width > 0, geometry.sampled.height > 0 else { return nil }
                size = geometry.visible
            } else {
                // Keep an explicit layout box even when metadata cannot be inspected safely.
                guard let width = n.props["width"]?.double, let height = n.props["height"]?.double else { return nil }
                size = CGSize(width: width, height: height)
            }
        default:
            return SceneCritic.screenBounds(n, evaluator: ev)
        }
        guard size.width > 0, size.height > 0 else { return nil }
        let box = CGRect(x: -size.width / 2, y: -size.height / 2, width: size.width, height: size.height)
        return SceneCritic.transformRect(box, matrix: n.world)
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
            guard !label.isEmpty else { continue }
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
