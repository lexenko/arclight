import CoreGraphics
import Foundation

extension SceneCritic {
    static func checkContrast2D(
        nodes: [EvalNode], rects: [String: CGRect], scene: Scene, time T: Double, evaluator ev: Evaluator,
        has3D: Bool, state: inout LayoutState
    ) -> [SceneIssue] {
        guard !has3D else { return [] }
        let bg = ev.background(scene, T: T)
        var out: [SceneIssue] = []
        for (idx, n) in nodes.enumerated() where n.node.type == "text" {
            guard !state.contrastNodes.contains(n.node.id), let r = rects[n.node.id] else { continue }
            guard let fg = n.color("color") ?? n.color("fill") ?? RGBA.parse(ev.resolve("$fg")), fg.a > 0.4 else {
                continue
            }
            let center = CGPoint(x: r.midX, y: r.midY)
            let hasBacking = nodes[..<idx].contains { prev in
                guard prev.node.type == "shape" || prev.node.type == "image", let pr = rects[prev.node.id] else {
                    return false
                }
                return pr.contains(center)
            }
            guard !hasBacking else { continue }
            let ratio = contrastRatio(fg, bg)
            if ratio < 2.8 {
                state.contrastNodes.insert(n.node.id)
                out.append(
                    SceneIssue(
                        severity: .warning, category: .contrast, node: n.node.id, time: T,
                        message: String(
                            format: "low contrast %.1f:1 against background — adjust color or add backing shape", ratio)
                    ))
            }
        }
        return out
    }

    private struct PixelSampler {
        let width: Int
        let height: Int
        let bytesPerRow: Int
        let pixels: [UInt8]

        init?(image: CGImage) {
            let w = image.width, h = image.height
            guard w > 0, h > 0 else { return nil }
            let row = w * 4
            let raw = UnsafeMutableRawPointer.allocate(
                byteCount: row * h, alignment: MemoryLayout<UInt32>.alignment)
            defer { raw.deallocate() }
            let info = CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue
            guard
                let ctx = CGContext(
                    data: raw, width: w, height: h, bitsPerComponent: 8, bytesPerRow: row,
                    space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: info)
            else { return nil }
            ctx.interpolationQuality = .none
            ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
            let buffer = UnsafeBufferPointer(
                start: raw.assumingMemoryBound(to: UInt8.self), count: row * h)
            width = w
            height = h
            bytesPerRow = row
            pixels = Array(buffer)
        }

        var narrowRange: Bool {
            var values: [Double] = []
            for y in 0..<18 {
                for x in 0..<32 {
                    if let c = rgba(
                        canvasX: Double(x) + 0.5, canvasY: Double(y) + 0.5, canvasWidth: 32, canvasHeight: 18),
                        c.a >= 0.5
                    {
                        values.append(SceneCritic.luminance(c))
                    }
                }
            }
            guard values.count >= 100 else { return false }
            values.sort()
            return values[values.count * 95 / 100] - values[values.count / 10] < 0.20
        }

        func rgba(canvasX x: Double, canvasY y: Double, canvasWidth W: Double, canvasHeight H: Double) -> RGBA? {
            guard W > 0, H > 0 else { return nil }
            let px = Int((x / W * Double(width)).rounded(.down))
            let py = Int((y / H * Double(height)).rounded(.down))
            guard px >= 0, px < width, py >= 0, py < height else { return nil }
            let offset = py * bytesPerRow + px * 4
            let r = Double(pixels[offset]) / 255
            let g = Double(pixels[offset + 1]) / 255
            let b = Double(pixels[offset + 2]) / 255
            let a = Double(pixels[offset + 3]) / 255
            guard a > 0 else { return RGBA(0, 0, 0, 0) }
            return RGBA(min(1, r / a), min(1, g / a), min(1, b / a), a)
        }
    }

    private static func colorDistance(_ a: RGBA, _ b: RGBA) -> Double {
        let dr = a.r - b.r, dg = a.g - b.g, db = a.b - b.b
        return sqrt(dr * dr + dg * dg + db * db)
    }

    static func checkSampledContrast(
        _ scene: Scene, evaluator ev: Evaluator, width W: Double, height H: Double,
        frames: [(time: Double, image: CGImage)], existing: [SceneIssue]
    ) -> [SceneIssue] {
        guard !frames.isEmpty, W > 0, H > 0 else { return [] }
        var out: [SceneIssue] = []
        var warned = Set<String>()
        var rangeWarned = false
        let canvas = CGRect(x: 0, y: 0, width: W, height: H)
        for (time, image) in frames.sorted(by: { $0.time < $1.time }) {
            let imgW = Double(image.width), imgH = Double(image.height)
            guard imgW > 0, imgH > 0 else { continue }
            let canvasAspect = W / H, frameAspect = imgW / imgH
            guard abs(frameAspect - canvasAspect) <= 0.05 * canvasAspect else { continue }
            guard let sampler = PixelSampler(image: image) else { continue }
            let nodes = ev.evaluate(scene, T: time)
            if nodes.contains(where: { $0.is3D && $0.opacity > 0.15 }) {
                let fade = ev.sceneValue(scene.post, scene, T: time)?["fade"]
                if !rangeWarned, time >= (fade?["in"]?.double ?? 0),
                    time <= scene.duration - (fade?["out"]?.double ?? 0),
                    sampler.narrowRange
                {
                    rangeWarned = true
                    out.append(
                        SceneIssue(
                            severity: .warning, category: .contrast, time: time,
                            message:
                                "Low contrast in sampled 3D frame (p95 − p10 luminance below 0.20). Check subject separation."
                        ))
                }
                continue
            }
            let maskIds = Set(nodes.compactMap { $0.props["mask"]?["node"]?.string })
            let draw2D = nodes.filter {
                !$0.is3D && !maskIds.contains($0.node.id) && $0.opacity > 0.15 && $0.node.type != "group"
            }
            var rects: [String: CGRect] = [:]
            for n in draw2D {
                if let r = screenBounds(n, evaluator: ev) { rects[n.node.id] = r }
            }
            for (idx, n) in draw2D.enumerated() where n.node.type == "text" {
                let id = n.node.id
                guard !warned.contains(id),
                    !existing.contains(where: { $0.category == .contrast && $0.node == id }),
                    let r = rects[id]
                else { continue }
                let center = CGPoint(x: r.midX, y: r.midY)
                let hasImageBacking = draw2D[..<idx].contains { prev in
                    guard prev.node.type == "image", let pr = rects[prev.node.id] else { return false }
                    return pr.contains(center)
                }
                guard hasImageBacking else { continue }
                guard
                    let fg = n.color("color") ?? n.color("fill") ?? RGBA.parse(ev.resolve("$fg")), fg.a > 0.4
                else { continue }
                let pad = max(4, min(24, Double(r.height) * 0.12))
                let sampleRect = r.insetBy(dx: -pad, dy: -pad).intersection(canvas)
                guard !sampleRect.isNull, sampleRect.width >= 1, sampleRect.height >= 1 else { continue }
                let cols = 14, rows = 14
                var interior: [Double] = []
                var ring: [Double] = []
                var all: [Double] = []
                for row in 0..<rows {
                    let cy = sampleRect.minY + sampleRect.height * (Double(row) + 0.5) / Double(rows)
                    for col in 0..<cols {
                        let cx = sampleRect.minX + sampleRect.width * (Double(col) + 0.5) / Double(cols)
                        guard let px = sampler.rgba(canvasX: cx, canvasY: cy, canvasWidth: W, canvasHeight: H)
                        else { continue }
                        guard px.a >= 0.25 else { continue }
                        let c = RGBA(px.r, px.g, px.b, 1)
                        let ratio = contrastRatio(fg, c)
                        all.append(ratio)
                        if r.contains(CGPoint(x: cx, y: cy)) {
                            if colorDistance(c, fg) >= 0.16 { interior.append(ratio) }
                        } else {
                            ring.append(ratio)
                        }
                    }
                }
                let ratios: [Double]
                if interior.count >= 8 {
                    ratios = interior
                } else if ring.count >= 8 {
                    ratios = ring
                } else if all.count >= 8 {
                    ratios = all
                } else {
                    continue
                }
                let median = ratios.sorted()[ratios.count / 2]
                if median < 2.8 {
                    warned.insert(id)
                    out.append(
                        SceneIssue(
                            severity: .warning, category: .contrast, node: id, time: time,
                            message: String(
                                format:
                                    "low contrast %.1f:1 against image backdrop (sampled rendered pixels) — add a backing shape/scrim or adjust text color",
                                median)
                        ))
                }
            }
        }
        return out
    }

    static func luminance(_ c: RGBA) -> Double {
        0.2126 * RGBA.toLinear(c.r) + 0.7152 * RGBA.toLinear(c.g) + 0.0722 * RGBA.toLinear(c.b)
    }

    static func contrastRatio(_ a: RGBA, _ b: RGBA) -> Double {
        let l1 = luminance(a), l2 = luminance(b)
        return (max(l1, l2) + 0.05) / (min(l1, l2) + 0.05)
    }
}
