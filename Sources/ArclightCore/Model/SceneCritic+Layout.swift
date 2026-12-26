import CoreGraphics
import CoreText
import Foundation
import simd

extension SceneCritic {
    static func checkFrame2D(
        nodes: [EvalNode], time T: Double, scene: Scene, width W: Double, height H: Double,
        evaluator ev: Evaluator, assets: URL?, state: inout LayoutState
    ) -> [SceneIssue] {
        let maskIds = Set(nodes.compactMap { $0.props["mask"]?["node"]?.string })
        let has3D = nodes.contains { $0.is3D }
        let draw2D = nodes.filter {
            !$0.is3D && !maskIds.contains($0.node.id) && $0.opacity > 0.15 && $0.node.type != "group"
        }
        var rects: [String: CGRect] = [:]
        var curvedInk: [String: [CGRect]] = [:]
        var texts: [(EvalNode, CGRect, String)] = []
        var issues: [SceneIssue] = []
        let canvas = CGRect(x: 0, y: 0, width: W, height: H)

        for n in draw2D {
            var slices: [CGRect] = []
            let bounds = screenBounds(n, evaluator: ev) { slice in
                slices.append(transformRect(slice, matrix: n.world))
            }
            guard let r = bounds else { continue }
            if !slices.isEmpty {
                curvedInk[n.node.id] = slices.map { $0.intersection(canvas) }.filter { !$0.isEmpty }
            }
            rects[n.node.id] = r
            if n.node.type == "text" {
                texts.append((n, r, TextLayoutInput.formatText(n)))
            }
            if let clip = checkOffscreen(n, rect: r, width: W, height: H, time: T, scene: scene, state: &state) {
                issues.append(clip)
            }
        }
        if texts.count > 5, !state.clutterWarned {
            // A kinetic title may animate each letter on a separate layer. Count sibling
            // letters together for density only. Keep each glyph for clipping and overlaps.
            var preceding = [String: CGRect]()
            var units = 0
            for (layer, rect, content) in texts.sorted(by: { $0.1.minX < $1.1.minX }) where canvas.intersects(rect) {
                let text = content.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !text.isEmpty else { continue }
                if let parent = layer.node.parent, text.count == 1, text.first?.isLetter == true {
                    if let previous = preceding.updateValue(rect, forKey: parent) {
                        let height = min(previous.height, rect.height)
                        if rect.minX - previous.maxX < height, abs(rect.midY - previous.midY) < height { continue }
                    }
                }
                units += 1
            }
            if units > 5 {
                state.clutterWarned = true
                issues.append(
                    SceneIssue(
                        severity: .warning, category: .layout, node: nil, time: T,
                        message:
                            "several simultaneous text elements — check the reading order and time available for each"))
            }
        }
        issues += checkOverlaps(texts: texts, curvedInk: curvedInk, time: T, state: &state)
        issues += checkContrast2D(
            nodes: draw2D, rects: rects, scene: scene, time: T, evaluator: ev, has3D: has3D, state: &state)
        issues += checkImageQuality(nodes: draw2D, time: T, assets: assets, state: &state)
        issues += checkDuplicateHeroImages(
            nodes: draw2D, rects: rects, width: W, height: H, time: T, state: &state)
        return issues
    }

    static func screenBounds(
        _ n: EvalNode, evaluator ev: Evaluator, curvedSlice: ((CGRect) -> Void)? = nil
    ) -> CGRect? {
        let local: CGRect?
        switch n.node.type {
        case "text":
            let l = TextLayoutInput(n, evaluator: ev).layout()
            guard !l.glyphs.isEmpty else { return nil }
            if let path = TextBaseline(n, layout: l) {
                local = path.inkBounds(l, n, onSlice: curvedSlice)
                break
            }
            var inkBox = CGRect.null
            for g in l.glyphs {
                var glyph = g.glyph
                let r = CTFontGetBoundingRectsForGlyphs(g.font, .default, &glyph, nil, 1)
                guard r.width > 0, r.height > 0 else { continue }
                let gr = CGRect(
                    x: g.x + r.minX, y: g.baseline - r.maxY, width: r.width, height: r.height)
                inkBox = inkBox.union(gr)
            }
            if inkBox.isNull || inkBox.isEmpty {
                let align = n.str("align", "left")
                let x = align == "center" ? -l.width / 2 : align == "right" ? -l.width : 0
                let top = l.lines.first?.top ?? 0, bottom = l.lines.last?.bottom ?? 0
                local = CGRect(x: x, y: top, width: l.width, height: max(1, bottom - top))
            } else {
                local = inkBox
            }
        case "shape":
            if n.str("shape", "rect") == "bezier" {
                local = Renderer.bezierBounds(n)
            } else if n.str("shape", "rect") == "line" {
                let to = n.props["to"]?.doubles ?? [100, 0]
                let dx = to.first ?? 100, dy = to.count > 1 ? to[1] : 0
                let sw = n.num("strokeWidth", 4)
                local = CGRect(x: 0, y: 0, width: dx, height: dy).standardized.insetBy(dx: -sw / 2, dy: -sw / 2)
            } else {
                let w = n.num("width", 100)
                let h = n.num("height", n.str("shape", "rect") == "ellipse" ? w : 100)
                local = CGRect(x: -w / 2, y: -h / 2, width: w, height: h)
            }
        case "symbol":
            let sz = n.num("size", 200)
            local = CGRect(x: -sz / 2, y: -sz / 2, width: sz, height: sz)
        case "image":
            guard let w = n.props["width"]?.double, let h = n.props["height"]?.double else { return nil }
            local = CGRect(x: -w / 2, y: -h / 2, width: w, height: h)
        default:
            local = nil
        }
        guard let box = local else { return nil }
        return transformRect(box, matrix: n.world)
    }

    static func transformRect(_ r: CGRect, matrix m: simd_float4x4) -> CGRect {
        let pts = [(r.minX, r.minY), (r.maxX, r.minY), (r.minX, r.maxY), (r.maxX, r.maxY)].map { px, py in
            m * SIMD4<Float>(Float(px), Float(py), 0, 1)
        }
        let xs = pts.map { Double($0.x) }, ys = pts.map { Double($0.y) }
        guard let x0 = xs.min(), let x1 = xs.max(), let y0 = ys.min(), let y1 = ys.max() else { return r }
        return CGRect(x: x0, y: y0, width: max(0, x1 - x0), height: max(0, y1 - y0))
    }

    private static func checkOffscreen(
        _ n: EvalNode, rect r: CGRect, width W: Double, height H: Double, time T: Double, scene: Scene,
        state: inout LayoutState
    ) -> SceneIssue? {
        guard !state.clippedNodes.contains(n.node.id), r.width > 0, r.height > 0 else { return nil }
        let isBackdrop = n.node.type != "text" && r.width >= 0.9 * W && r.height >= 0.9 * H
        if isBackdrop { return nil }
        let canvas = CGRect(x: 0, y: 0, width: W, height: H)
        let inter = r.intersection(canvas)
        let area = r.width * r.height
        let interArea = inter.isNull ? 0 : inter.width * inter.height
        let outside = 1 - interArea / max(area, 1)

        if n.node.type == "text" {
            let s = n.node.start ?? 0, e = n.node.end ?? scene.duration
            let steady =
                T >= s + 0.4 && T <= e - 0.3 && n.node.props["x"]?.isAnimated != true
                && n.node.props["y"]?.isAnimated != true
            let edgeClip = steady && (r.minX < -4 || r.maxX > W + 4 || r.minY < -4 || r.maxY > H + 4)
            guard outside > 0.15 || edgeClip else { return nil }
            state.clippedNodes.insert(n.node.id)
            return SceneIssue(
                severity: .error, category: .layout, node: n.node.id, time: T,
                message: clipMessage(r, width: W, height: H, isText: true))
        }
        guard interArea <= 0 else { return nil }
        let s = n.node.start ?? 0, e = n.node.end ?? scene.duration
        guard T >= s + 0.35 && T <= e - 0.35 else { return nil }
        state.clippedNodes.insert(n.node.id)
        return SceneIssue(
            severity: .error, category: .layout, node: n.node.id, time: T,
            message: clipMessage(r, width: W, height: H, isText: false))
    }

    private static func clipMessage(_ r: CGRect, width W: Double, height H: Double, isText: Bool) -> String {
        var edges: [String] = []
        if r.minX < 0 { edges.append("\(Int((-r.minX).rounded()))px past left edge (minX=\(Int(r.minX.rounded())))") }
        if r.maxX > W {
            edges.append("\(Int((r.maxX - W).rounded()))px past right edge (maxX=\(Int(r.maxX.rounded())) > \(Int(W)))")
        }
        if r.minY < 0 { edges.append("\(Int((-r.minY).rounded()))px past top edge (minY=\(Int(r.minY.rounded())))") }
        if r.maxY > H {
            edges.append(
                "\(Int((r.maxY - H).rounded()))px past bottom edge (maxY=\(Int(r.maxY.rounded())) > \(Int(H)))")
        }
        let detail = edges.isEmpty ? "off-screen" : edges.joined(separator: ", ")
        return isText
            ? "clipped \(detail) — shift x/y inside canvas or reduce size" : "completely off-screen (\(detail))"
    }

    private static func checkOverlaps(
        texts: [(EvalNode, CGRect, String)], curvedInk: [String: [CGRect]], time T: Double, state: inout LayoutState
    ) -> [SceneIssue] {
        var out: [SceneIssue] = []
        for i in 0..<texts.count {
            for j in (i + 1)..<texts.count {
                let (a, ra, ta) = texts[i], (b, rb, tb) = texts[j]
                let key = a.node.id < b.node.id ? "\(a.node.id)|\(b.node.id)" : "\(b.node.id)|\(a.node.id)"
                guard !state.overlapPairs.contains(key) else { continue }
                if ta == tb, hypot(ra.midX - rb.midX, ra.midY - rb.midY) <= 8 { continue }
                let inter = ra.intersection(rb)
                guard !inter.isNull, inter.width > 0, inter.height > 0 else { continue }
                let minArea = min(ra.width * ra.height, rb.width * rb.height)
                guard minArea > 0, inter.width * inter.height > 0.12 * minArea else { continue }
                if curvedInk[a.node.id] != nil || curvedInk[b.node.id] != nil {
                    let left = curvedInk[a.node.id] ?? [ra], right = curvedInk[b.node.id] ?? [rb]
                    guard left.contains(where: { x in x.intersects(inter) && right.contains(where: x.intersects) })
                    else { continue }
                }
                state.overlapPairs.insert(key)
                let aStart = a.node.start ?? 0, bStart = b.node.start ?? 0
                let earlier = aStart <= bStart ? a.node.id : b.node.id
                let later = aStart <= bStart ? b.node.id : a.node.id
                let dy = Int(ceil(inter.height + 16))
                out.append(
                    SceneIssue(
                        severity: .error, category: .layout, node: b.node.id, time: T,
                        message:
                            "overlaps \(a.node.id) (\(Int(inter.width.rounded()))x\(Int(inter.height.rounded()))px) — set \"out\" on \(earlier) before \(later) enters, or separate y by >= \(dy)px"
                    ))
            }
        }
        return out
    }

    static func checkSpanAndSize(
        _ scene: Scene, width W: Double, height H: Double, state: inout LayoutState
    ) -> [SceneIssue] {
        var out: [SceneIssue] = []
        let longEdge = max(W, H)
        let canvasScale = longEdge >= 3840 ? longEdge / 1920.0 : 1.0
        for n in scene.nodes where n.type == "text" {
            let a = max(0, n.start ?? 0), b = min(scene.duration, n.end ?? scene.duration)
            if scene.duration >= 2, b > a, (b - a) < 0.55, !state.shortWarned.contains(n.id) {
                state.shortWarned.insert(n.id)
                out.append(
                    SceneIssue(
                        severity: .warning, category: .layout, node: n.id, time: a,
                        message: String(
                            format: "visible for only %.2fs — hold text >= 1.2s so viewers can read it", b - a)))
            }
            if W >= 1280, case .value(let v)? = n.props["size"], let sz = v.double,
                sz < 20 * canvasScale, !state.tinyWarned.contains(n.id)
            {
                state.tinyWarned.insert(n.id)
                if canvasScale > 1.05 {
                    let recommended = Int((24 * canvasScale).rounded())
                    out.append(
                        SceneIssue(
                            severity: .warning, category: .layout, node: n.id,
                            message:
                                "text size \(Format.number(sz))px is undersized on 4K \(Int(longEdge))px canvas (>= \(recommended)px recommended)"
                        ))
                } else {
                    out.append(
                        SceneIssue(
                            severity: .warning, category: .layout, node: n.id,
                            message:
                                "text size \(Format.number(sz))px is very small on \(Int(W))px canvas (>= 24px recommended)"
                        ))
                }
            }
        }
        return out
    }
}
