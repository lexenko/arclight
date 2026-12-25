import Foundation
import simd

extension SceneCritic {
    static func checkLighting(
        _ scene: Scene, samples: [(Double, [EvalNode])], evaluator ev: Evaluator
    ) -> [SceneIssue] {
        var issues: [SceneIssue] = []
        var unsupported = Set<String>(), poolWarnings = Set<String>()
        var needsTonemap = false, highThreshold = false, hasSource = false
        for (time, sample) in samples {
            let nodes = sample.filter { $0.opacity > 0.0001 }
            let post = ev.sceneValue(scene.post, scene, T: time)
            let bloom = post?["bloom"]
            let glowing = (bloom?.double ?? bloom?["intensity"]?.double ?? 0) > 0
            let high = glowing && (bloom?["threshold"]?.double ?? 1) >= 1
            highThreshold = highThreshold || high
            var bright = false
            for n in nodes {
                let id = n.node.id
                if high && (n.hasEmission || n.cardBlend == .add || (!n.is3D && n.str("blend", "") == "add")) {
                    hasSource = true
                }
                guard n.is3D else { continue }
                if !unsupported.contains(id) {
                    var ignored = ["effects", "adjust"].filter { n.props[$0]?.object?.isEmpty == false }
                    let blend = n.str("blend", "normal")
                    if blend != "normal" && n.cardBlend == nil { ignored.append("blend \"\(blend)\"") }
                    if !ignored.isEmpty {
                        unsupported.insert(id)
                        issues.append(
                            SceneIssue(
                                severity: .warning, category: .space, node: id, time: time,
                                message:
                                    "3D ignores \(ignored.joined(separator: ", ")). Use a 2D layer or add, screen or multiply on a 3D shape or image."
                            ))
                    }
                }
                let single = n.node.type == "light"
                guard single || n.node.type == "repeater" else { continue }
                let is3DEmitter =
                    single && (n.props["kind"] != nil || n.props["range"] != nil || n.props["target"] != nil)
                let pool = n.props["pool"]?.object
                let drawsPool = pool != nil || (single && !is3DEmitter)
                let power = drawsPool ? (pool?["intensity"]?.double ?? 1.2) : 0
                let emitPower = is3DEmitter ? n.num("intensity", 1) : 0
                let beam = n.props["beam"]?.object
                let cone = n.props["cone"]?.object
                let peak = max(
                    power, emitPower, beam?["intensity"]?.double ?? (beam == nil ? 0 : 0.12),
                    cone?["intensity"]?.double ?? (cone == nil ? 0 : 1))
                if high && (peak > 0 || cone != nil) { hasSource = true }
                if peak > 1.2 { bright = true }
                if single, drawsPool, power > 0, !poolWarnings.contains(id),
                    let warning = poolWarning(n, nodes: nodes, background: ev.background(scene, T: time))
                {
                    poolWarnings.insert(id)
                    issues.append(
                        SceneIssue(severity: .warning, category: .space, node: id, time: time, message: warning))
                }
            }
            if (glowing || bright) && post?["tonemap"]?.bool != true { needsTonemap = true }
        }
        if highThreshold && !hasSource {
            issues.append(
                SceneIssue(
                    severity: .warning, category: .contrast,
                    message:
                        "Bloom threshold ≥ 1 with no emissive or light source. Add a practical or lower the threshold.")
            )
        }
        if needsTonemap {
            issues.append(
                SceneIssue(
                    severity: .warning, category: .contrast,
                    message:
                        "Bloom or bright lights can clip highlights. Set post.tonemap to true for a softer roll-off."))
        }
        return issues
    }

    // Probe the pool centre against horizontal receivers in their own coordinates. Textured
    // surfaces have unknown luminance, so only diagnose colours we can actually evaluate.
    private static func poolWarning(_ light: EvalNode, nodes: [EvalNode], background: RGBA) -> String? {
        let p = light.world.columns.3
        let modulated = light.props["pool"]?["blend"]?.string == "light"
        var receiver: RGBA? = background
        for n in nodes where n.is3D && n.opacity >= 0.5 {
            if n.node.type == "box" {
                guard abs(n.world.columns.1.y) > 0.99 * simd_length(n.world.columns.1) else { continue }
                let size = n.props["size"]?.doubles ?? [400, 400, 400]
                let q = n.world.inverse * p
                let inside = n.bool("inside", false)
                let name = inside ? "bottom" : "top"
                let face = n.props[name]
                guard size.count == 3, face?.bool != false,
                    abs(q.x) <= Float(size[0]) / 2, abs(q.z) <= Float(size[2]) / 2,
                    abs(q.y - (inside ? 1 : -1) * Float(size[1]) / 2) <= 2
                else { continue }
                receiver =
                    face?["src"] == nil && n.faceEmission(name) == 0
                    ? RGBA.parse(face?["color"]) ?? n.color("color") : nil
            } else if n.node.type == "shape" || n.node.type == "image" {
                guard n.cardBlend == nil, abs(n.world.columns.2.y) > 0.999 else { continue }
                let shape = n.str("shape", "rect")
                let w = n.num("width", n.node.type == "shape" ? 100 : 0)
                let h = n.num("height", shape == "ellipse" ? w : 100)
                guard w > 0, h > 0, shape == "rect" || shape == "ellipse" else { continue }
                let q = n.world.inverse * p
                let x = abs(q.x) * 2 / Float(w), y = abs(q.y) * 2 / Float(h)
                guard x <= 1, y <= 1, shape != "ellipse" || x * x + y * y <= 1 else { continue }
                let above = p.y - n.world.columns.3.y
                guard above >= -0.01, above <= 10 else { continue }
                if n.node.type == "shape" {
                    guard let fill = n.color("fill"), fill.a * n.opacity >= 0.5 else { continue }
                    receiver = n.hasEmission ? nil : fill
                } else {
                    receiver = nil
                }
                if modulated, let receiver, luminance(receiver) < 0.03 {
                    return
                        "Pool blend \"light\" multiplies a near-black card '\(n.node.id)' that may leave the pool occluded. Use add and a translucent multiply shadow."
                }
                if above > 0.01 || (receiver.map(luminance) ?? 1) < 0.03 || n.node.type == "image" {
                    return
                        "Light pool may be occluded by 3D card '\(n.node.id)'. Use a translucent multiply shadow or move the pool above the card."
                }
            }
        }
        if modulated, let receiver, luminance(receiver) < 0.03 {
            return "Pool blend \"light\" multiplies a near-black surface. Use \"add\" or brighten the receiver."
        }
        return nil
    }
}
