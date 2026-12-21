import CoreGraphics
import Foundation
import simd

extension SceneCritic {
    private static let foregroundSubjectTypes: Set<String> = ["image", "shape", "symbol", "text"]

    static func checkCompetingMotion(
        _ scene: Scene, samples: [(Double, [EvalNode])], width W: Double, height H: Double,
        evaluator ev: Evaluator
    ) -> [SceneIssue] {
        guard !scene.isDraft, samples.count >= 2, W > 0, H > 0 else { return [] }
        let maskIds = Set(scene.nodes.compactMap { $0.props["mask"]?.json["node"]?.string })
        let byId = Dictionary(scene.nodes.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        let longEdge = max(W, H)
        let areaMin = 0.008 * W * H
        let longMin = 0.06 * longEdge
        let moveThreshold = max(2.0, 0.0015 * longEdge)
        let canvas = CGRect(x: 0, y: 0, width: W, height: H)
        let maps: [[String: EvalNode]] = samples.map { _, nodes in
            Dictionary(nodes.map { ($0.node.id, $0) }, uniquingKeysWith: { a, _ in a })
        }
        for (i, (T, nodes)) in samples.enumerated() {
            var subjects: [String: (area: Double, motion: Double)] = [:]
            for n in nodes
            where foregroundSubjectTypes.contains(n.node.type) && !n.is3D && n.opacity > 0.25
                && !maskIds.contains(n.node.id)
            {
                guard let rect = screenBounds(n, evaluator: ev), rect.width > 0, rect.height > 0 else { continue }
                let inter = rect.intersection(canvas)
                guard !inter.isNull, inter.width > 0, inter.height > 0 else { continue }
                let area = Double(rect.width * rect.height)
                guard (inter.width * inter.height) / area >= 0.5 else { continue }
                guard !(rect.width >= 0.9 * W && rect.height >= 0.9 * H) else { continue }
                guard area >= areaMin, max(rect.width, rect.height) >= longMin else { continue }
                guard
                    let motion = nodeMotion(
                        id: n.node.id, sampleIndex: i, samples: samples, maps: maps,
                        moveThreshold: moveThreshold, width: W, height: H)
                else { continue }
                let key = movingSubjectKey(for: n.node, byId: byId)
                if let old = subjects[key] {
                    subjects[key] = (max(old.area, area), max(old.motion, motion))
                } else {
                    subjects[key] = (area, motion)
                }
            }
            guard subjects.count >= 5 else { continue }
            let areas = subjects.values.map { $0.area }.sorted(by: >)
            let motions = subjects.values.map { $0.motion }.sorted(by: >)
            let visualHierarchy = areas.count >= 2 && areas[0] >= 1.8 * max(areas[1], 1)
            let motionHierarchy = motions.count >= 2 && motions[0] >= 2.5 * max(motions[1], 0.001)
            guard !visualHierarchy, !motionHierarchy else { continue }
            return [
                SceneIssue(
                    severity: .warning, category: .motion, node: nil, time: T,
                    message:
                        "\(subjects.count) foreground subjects move at once with no visual hierarchy — give one hero the lead action, stagger entrances, or calm secondary motion"
                )
            ]
        }
        return []
    }

    private static func movingSubjectKey(for n: Node, byId: [String: Node]) -> String {
        var cur = n.parent.flatMap { byId[$0] }
        var top: String?
        var hops = 0
        while let c = cur, hops < 32 {
            if c.type == "group", hasTransformMotion(c) { top = c.id }
            cur = c.parent.flatMap { byId[$0] }
            hops += 1
        }
        return top ?? n.id
    }

    private static func hasTransformMotion(_ n: Node) -> Bool {
        let keys: Set<String> = [
            "x", "y", "z", "scale", "rotation", "rotationX", "rotationY", "anchor", "skew",
        ]
        for key in keys {
            guard let p = n.props[key] else { continue }
            if p.isAnimated { return true }
        }
        return false
    }

    private static func nodeMotion(
        id: String, sampleIndex i: Int, samples: [(Double, [EvalNode])], maps: [[String: EvalNode]],
        moveThreshold: Double, width W: Double, height H: Double
    ) -> Double? {
        guard let cur = maps[i][id] else { return nil }
        var moved = false
        var best = 0.0
        for j in [i - 1, i + 1] where j >= 0 && j < samples.count {
            guard let other = maps[j][id] else { continue }
            let delta = worldMotion(cur.world, other.world)
            if delta.translation > moveThreshold || delta.scale > 0.004 || delta.rotation > 0.0087 {
                moved = true
            }
            let score =
                delta.translation + delta.scale * max(W, H) * 0.5 + delta.rotation * max(W, H) * 0.1
            best = max(best, score)
        }
        return moved ? best : nil
    }

    private static func worldMotion(
        _ a: simd_float4x4, _ b: simd_float4x4
    ) -> (translation: Double, scale: Double, rotation: Double) {
        let ta = SIMD2<Double>(Double(a.columns.3.x), Double(a.columns.3.y))
        let tb = SIMD2<Double>(Double(b.columns.3.x), Double(b.columns.3.y))
        let translation = simd_length(tb - ta)
        let xa = SIMD2<Double>(Double(a.columns.0.x), Double(a.columns.0.y))
        let xb = SIMD2<Double>(Double(b.columns.0.x), Double(b.columns.0.y))
        let ya = SIMD2<Double>(Double(a.columns.1.x), Double(a.columns.1.y))
        let yb = SIMD2<Double>(Double(b.columns.1.x), Double(b.columns.1.y))
        let sxa = max(simd_length(xa), 1e-6), sxb = max(simd_length(xb), 1e-6)
        let sya = max(simd_length(ya), 1e-6), syb = max(simd_length(yb), 1e-6)
        let scale = max(abs(sxb - sxa) / sxa, abs(syb - sya) / sya)
        let ra = atan2(xa.y, xa.x), rb = atan2(xb.y, xb.x)
        var rotation = abs(rb - ra)
        if rotation > .pi { rotation = 2 * .pi - rotation }
        return (translation, scale, rotation)
    }

    static func checkMotion(_ scene: Scene, samples: [(Double, [EvalNode])]) -> [SceneIssue] {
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
}
