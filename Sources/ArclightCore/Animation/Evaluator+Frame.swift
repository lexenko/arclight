import Foundation
import simd

extension Evaluator {
    public func evaluate(_ scene: Scene, T: Double) -> [EvalNode] {
        let frame = EvaluationFrame(scene, time: T)
        let markers = Dictionary((scene.markers ?? []).map { ($0.name, $0.t) }, uniquingKeysWith: { a, _ in a })
        expr.markerProvider = { markers[$0] }
        // Expressions also run after evaluate returns (for example in the camera).
        // Keep their frame available without retaining the evaluator that owns this engine.
        expr.litProvider = { [weak self] id in
            guard let self else { return (0, 0) }
            return frame.statistics(for: id, using: self)
        }
        return frame.active.compactMap { frame.evaluate($0, using: self, depth: 0) }
    }
}

/// One sample's memo tables. No reference back to the evaluator or its JS context.
private final class EvaluationFrame {
    private struct CamCtx {
        let base: simd_float4x4
        let props: [String: JSONValue]
    }

    let active: [Node]
    private let byId: [String: Node]
    private let time: Double
    private let duration: Double
    private var memo: [String: EvalNode?] = [:]
    private var plainWorlds: [String: simd_float4x4] = [:]
    private var camCtxs: [String: CamCtx] = [:]
    private var stats: [String: (lit: Int, total: Int)] = [:]

    init(_ scene: Scene, time: Double) {
        self.time = time
        duration = scene.duration
        // Frame sequences tend to have one active layer among hundreds of stills.
        // Filter before building lookup tables or allocating per-layer evaluation state.
        active = scene.nodes.filter { node in
            let end = node.end ?? scene.duration
            return time >= (node.start ?? 0) && (time < end || end >= scene.duration)
        }
        byId = active.byID
    }

    func statistics(for id: String, using evaluator: Evaluator) -> (lit: Int, total: Int) {
        if let result = stats[id] { return result }
        guard let node = byId[id], node.type == "repeater", let e = evaluate(node, using: evaluator, depth: 1)
        else { return (0, 0) }
        // A repeater's own instance expressions can ask for statistics, including indirectly.
        stats[id] = (0, 0)
        let items = e.props["items"]?.array?.compactMap(\.object) ?? [[:]]
        let instances = InstanceLayout.build(e, items: items, evaluator: evaluator, T: time, duration: duration)
        let result = (instances.lazy.filter { $0.lit >= 0.5 }.count, instances.count)
        stats[id] = result
        return result
    }

    func evaluate(_ n: Node, using evaluator: Evaluator, depth: Int) -> EvalNode? {
        if let m = memo[n.id] { return m }
        guard depth < 64 else { return nil }
        // A parent cycle can exhaust a worker's stack before the depth limit.
        // Mark the node absent while resolving it, then replace it on success.
        memo[n.id] = .some(nil)
        let start = n.start ?? 0
        var parentPlain = matrix_identity_float4x4, parentOpacity = 1.0, parent3D = false
        var inheritedT = time
        var camCtx: CamCtx?
        if let pid = n.parent {
            // A trimmed parent hides its subtree. Its children must not jump to canvas coordinates.
            guard let p = byId[pid], let pe = evaluate(p, using: evaluator, depth: depth + 1) else { return nil }
            parentPlain = plainWorlds[p.id] ?? pe.world
            parentOpacity = pe.opacity
            parent3D = pe.is3D
            inheritedT = pe.t + Double(p.start ?? 0)
            if p.type == "group", let c = pe.props["camera"]?.object, !c.isEmpty {
                camCtx = CamCtx(base: parentPlain, props: c)
            } else {
                camCtx = camCtxs[p.id]
            }
        }
        var tAnim = inheritedT
        if case .value(let sv)? = n.props["step"], let s = sv.double, s > 1 {
            tAnim = (tAnim * evaluator.fps / s).rounded(.down) * s / evaluator.fps
        }
        let t = tAnim - start
        let props = properties(of: n, localTime: t, using: evaluator)
        if props["visible"]?.bool == false { return nil }
        let plain = parentPlain * Evaluator.localMatrix(props)
        plainWorlds[n.id] = plain
        camCtxs[n.id] = camCtx
        var world = plain
        if let camCtx {
            let mc = Evaluator.cameraMatrix(camCtx.props, parallax: props["parallax"]?.double ?? 0)
            world = camCtx.base * mc * camCtx.base.inverse * plain
        }
        var e = EvalNode(
            node: n, world: world, opacity: parentOpacity * (props["opacity"]?.double ?? 1), t: t, props: props)
        e.is3D = props["3d"]?.bool ?? (parent3D || Schema.always3D.contains(n.type))
        memo[n.id] = e
        return e
    }

    private func properties(of n: Node, localTime t: Double, using evaluator: Evaluator) -> [String: JSONValue] {
        var props: [String: JSONValue] = [:]
        for (k, p) in n.props {
            // A title can itself be a color name. Keep its literal spelling until
            // the new cue. Each held emphasis key is a separate gesture, too.
            if n.type == "text", case .keys(let keys) = p,
                (k == "text" && n.props["textChange"] != nil && n.props["textChange"] != .value(false))
                    || (k == "textAccent" && keys.first(where: { $0.t > t })?.ease == .hold),
                let key = keys.last(where: { $0.t <= t }) ?? keys.first
            {
                props[k] = evaluator.resolve(key.v)
                continue
            }
            props[k] = evaluator.value(p, t: t, T: time, duration: duration)
            if case .value = p, let v = props[k] {
                props[k] = evaluator.nestedKeyframes(v, type: n.type, prop: k, t: t, T: time, duration: duration)
            }
        }
        if let variant = evaluator.variant {
            if n.type == "text", let source = props["text"]?.string, let translated = variant.text[source] {
                props["text"] = .string(translated)
            }
            if n.type == "image", let source = props["src"]?.string, let localized = variant.images[source] {
                props["src"] = .string(localized)
            }
        }
        return props
    }
}
