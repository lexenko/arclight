import CoreGraphics
import CoreText
import Foundation
import simd

public struct SceneIssue: Equatable, Sendable {
    public enum Category: String, Sendable { case layout, space, motion, contrast }
    public enum Severity: String, Sendable { case error, warning }

    public var severity: Severity
    public var category: Category
    public var node: String?
    public var time: Double?
    public var message: String

    public init(severity: Severity, category: Category, node: String? = nil, time: Double? = nil, message: String) {
        self.severity = severity
        self.category = category
        self.node = node
        self.time = time
        self.message = message
    }

    public var line: String {
        let who = node ?? "scene"
        let at = time.map { "@\(Format.number($0))s" } ?? ""
        return "\(severity.rawValue) [\(category.rawValue)] \(who)\(at): \(message)"
    }
}

public enum SceneCritic {
    struct LayoutState {
        var clippedNodes = Set<String>()
        var overlapPairs = Set<String>()
        var contrastNodes = Set<String>()
        var clutterWarned = false
        var shortWarned = Set<String>()
        var tinyWarned = Set<String>()
    }

    public static func report(_ issues: [SceneIssue]) -> String {
        issues.isEmpty ? "no issues" : issues.map(\.line).joined(separator: "\n")
    }

    public static func analyze(_ scene: Scene, project: Project, expr: ExprEngine = ExprEngine()) -> [SceneIssue] {
        guard scene.duration > 0 else { return [] }
        let theme = scene.theme(over: project.theme)
        let ev = Evaluator(theme: theme, expr: expr)
        let (cw, ch) = project.size(for: scene)
        let W = Double(cw), H = Double(ch)
        let times = sampleTimes(scene)
        let samples = times.map { ($0, ev.evaluate(scene, T: $0)) }

        var issues: [SceneIssue] = []
        var state = LayoutState()
        for (T, nodes) in samples {
            issues += checkFrame2D(
                nodes: nodes, time: T, scene: scene, width: W, height: H, evaluator: ev, state: &state)
        }
        issues += checkSpanAndSize(scene, width: W, state: &state)
        issues += checkSpace(scene, samples: samples, width: W, height: H, evaluator: ev)
        issues += checkMotion(scene, samples: samples)
        return sorted(issues)
    }

    static func sorted(_ issues: [SceneIssue]) -> [SceneIssue] {
        issues.sorted {
            if $0.severity != $1.severity { return $0.severity == .error }
            if $0.category != $1.category { return $0.category.rawValue < $1.category.rawValue }
            return ($0.time ?? -1) < ($1.time ?? -1)
        }
    }

    static func sampleTimes(_ scene: Scene) -> [Double] {
        let d = scene.duration
        var raw = [0.1, 0.25, 0.45, 0.65, 0.85, 0.96].map { ($0 * d).rounded(places: 2) }
        for n in scene.nodes where n.type != "group" {
            let a = max(0, n.start ?? 0), b = min(d, n.end ?? d)
            if b > a { raw.append(((a + b) / 2).rounded(places: 2)) }
        }
        raw.sort()
        var merged: [Double] = []
        for t in raw where t >= 0 && t <= d {
            if let last = merged.last, abs(t - last) < 0.08 { continue }
            merged.append(t)
        }
        if merged.count <= 12 { return merged }
        let step = Double(merged.count - 1) / 11.0
        return (0..<12).map { merged[Int((Double($0) * step).rounded())] }
    }

    private static func checkFrame2D(
        nodes: [EvalNode], time T: Double, scene: Scene, width W: Double, height H: Double,
        evaluator ev: Evaluator, state: inout LayoutState
    ) -> [SceneIssue] {
        let maskIds = Set(nodes.compactMap { $0.props["mask"]?["node"]?.string })
        let has3D = nodes.contains { $0.is3D }
        let draw2D = nodes.filter {
            !$0.is3D && !maskIds.contains($0.node.id) && $0.opacity > 0.15 && $0.node.type != "group"
        }
        var rects: [String: CGRect] = [:]
        var texts: [(EvalNode, CGRect, String)] = []
        var issues: [SceneIssue] = []

        for n in draw2D {
            guard let r = screenBounds(n, evaluator: ev) else { continue }
            rects[n.node.id] = r
            if n.node.type == "text" {
                texts.append((n, r, Renderer.formatText(n)))
            }
            if let clip = checkOffscreen(n, rect: r, width: W, height: H, time: T, scene: scene, state: &state) {
                issues.append(clip)
            }
        }
        if texts.count > 5, !state.clutterWarned {
            state.clutterWarned = true
            issues.append(
                SceneIssue(
                    severity: .warning, category: .layout, node: nil, time: T,
                    message: "\(texts.count) simultaneous text layers — keep at most 3-4 readable elements per beat"))
        }
        issues += checkOverlaps(texts: texts, time: T, state: &state)
        issues += checkContrast2D(
            nodes: draw2D, rects: rects, scene: scene, time: T, evaluator: ev, has3D: has3D, state: &state)
        return issues
    }

    static func screenBounds(_ n: EvalNode, evaluator ev: Evaluator) -> CGRect? {
        let local: CGRect?
        switch n.node.type {
        case "text":
            let content = Renderer.formatText(n)
            guard !content.isEmpty else { return nil }
            let font = n.str("font", ev.resolve("$display").string ?? "Helvetica-Bold")
            let l = TextLayout(
                text: content, fontName: font, size: n.num("size", 100), tracking: n.num("tracking", 0),
                lineHeight: n.num("lineHeight", 1.1), align: n.str("align", "left"), tabular: n.bool("tabular", false))
            guard !l.glyphs.isEmpty else { return nil }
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
            if n.str("shape", "rect") == "line" {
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

    private static func transformRect(_ r: CGRect, matrix m: simd_float4x4) -> CGRect {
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
        texts: [(EvalNode, CGRect, String)], time T: Double, state: inout LayoutState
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

    private static func checkContrast2D(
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

    private static func checkSpanAndSize(_ scene: Scene, width W: Double, state: inout LayoutState) -> [SceneIssue] {
        var out: [SceneIssue] = []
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
            if W >= 1280, case .value(let v)? = n.props["size"], let sz = v.double, sz < 20,
                !state.tinyWarned.contains(n.id)
            {
                state.tinyWarned.insert(n.id)
                out.append(
                    SceneIssue(
                        severity: .warning, category: .layout, node: n.id,
                        message:
                            "text size \(Format.number(sz))px is very small on \(Int(W))px canvas (>= 24px recommended)"
                    ))
            }
        }
        return out
    }

    private static func checkMotion(_ scene: Scene, samples: [(Double, [EvalNode])]) -> [SceneIssue] {
        guard !scene.isDraft, scene.duration > 1.2 else { return [] }
        var out: [SceneIssue] = []
        let sceneAnimated =
            scene.camera?.isAnimated == true || scene.fog?.isAnimated == true || scene.post?.isAnimated == true
        let anyNodeAnimated = scene.nodes.contains { isNodeAnimated($0) }
        if scene.duration >= 2, !sceneAnimated, !anyNodeAnimated {
            out.append(
                SceneIssue(
                    severity: .warning, category: .motion, node: nil,
                    message: "static scene — animate layers (keyframes, reveal, expressions) or camera"))
        }
        let staticStartZero = scene.nodes.filter {
            $0.type != "group" && $0.props["inside"] != .value(.bool(true)) && ($0.start ?? 0) <= 0.01
                && !isNodeAnimated($0)
        }
        if scene.camera?.isAnimated != true, staticStartZero.count >= 5 {
            out.append(
                SceneIssue(
                    severity: .warning, category: .motion, node: nil, time: 0,
                    message:
                        "\(staticStartZero.count) layers appear statically at t=0 — stagger entrances or split into timed beats"
                ))
        }
        if scene.duration >= 3, scene.camera?.isAnimated != true {
            let maskIds = Set(scene.nodes.compactMap { $0.props["mask"]?.json["node"]?.string })
            let visual = scene.nodes.filter {
                !["group", "light"].contains($0.type)
                    && $0.props["inside"] != .value(.bool(true))
                    && !maskIds.contains($0.id)
            }
            if visual.count >= 4 {
                let ownAnimated = visual.filter { isNodeAnimated($0) }.count
                if anyNodeAnimated, Double(ownAnimated) / Double(visual.count) <= 0.25 {
                    out.append(
                        SceneIssue(
                            severity: .warning, category: .motion, node: nil,
                            message:
                                "only \(ownAnimated)/\(visual.count) visual layers animate independently — animate foreground, midground, shadows, lighting, or masks instead of only zooming static plates"
                        ))
                }
            }
            let groups = scene.nodes.filter {
                $0.type == "group" && $0.parent == nil
                    && (($0.start ?? 0) > 0.01 || ($0.end ?? scene.duration) < scene.duration - 0.05)
            }.sorted { ($0.start ?? 0) < ($1.start ?? 0) }
            var abruptCuts = 0
            if groups.count >= 2 {
                for i in 0..<(groups.count - 1) {
                    let cut = groups[i].end ?? scene.duration
                    let nextStart = groups[i + 1].start ?? 0
                    guard abs(cut - nextStart) <= 0.05 else { continue }
                    let bridged = scene.nodes.contains { n in
                        guard n.type != "group" else { return false }
                        let s = n.start ?? 0, e = n.end ?? scene.duration
                        return s < cut - 0.15 && e > cut + 0.15 && isNodeAnimated(n)
                    }
                    if !bridged { abruptCuts += 1 }
                }
            }
            if abruptCuts >= 2 {
                out.append(
                    SceneIssue(
                        severity: .warning, category: .motion, node: nil,
                        message:
                            "abrupt slideshow cuts between beat groups — bridge beats with overlapping masks/wipes, crossfades, camera motion, or shared moving layers"
                    ))
            }
        }
        let d = scene.duration
        for (T, nodes) in samples where T >= 0.2 * d && T <= 0.9 * d {
            let visible = nodes.filter {
                $0.node.type != "group" && !($0.node.type == "box" && $0.bool("inside", false)) && $0.opacity > 0.05
            }
            if visible.isEmpty {
                out.append(
                    SceneIssue(
                        severity: .warning, category: .motion, node: nil, time: T,
                        message: "empty frame (0 visible layers) — check layer in/out timing"))
                break
            }
        }
        return out
    }

    static func isNodeAnimated(_ n: Node) -> Bool {
        if n.props["reveal"] != nil { return true }
        for (k, p) in n.props {
            if p.isAnimated { return true }
            if case .value(let v) = p, case .object(let o) = v {
                for (sub, sv) in o {
                    if Schema.nestedKeys(type: n.type, prop: k, key: sub, sv) != nil { return true }
                    if case .expr = try? Prop(json: sv) { return true }
                }
            }
        }
        return false
    }

    static func luminance(_ c: RGBA) -> Double {
        0.2126 * RGBA.toLinear(c.r) + 0.7152 * RGBA.toLinear(c.g) + 0.0722 * RGBA.toLinear(c.b)
    }

    static func contrastRatio(_ a: RGBA, _ b: RGBA) -> Double {
        let l1 = luminance(a), l2 = luminance(b)
        return (max(l1, l2) + 0.05) / (min(l1, l2) + 0.05)
    }
}
