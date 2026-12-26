import Foundation
import simd

struct Instance {
    var pos: SIMD3<Float>
    var scale: Float = 1
    var opacity: Float = 1
    var lit: Float = 0
    var variant: Int = 0
    var color: RGBA?
    var yaw: Float = 0
}

enum InstanceLayout {
    static func rand(_ s: Double) -> Double { let x = sin(s * 12.9898 + 78.233) * 43758.5453; return x - floor(x) }

    static func positions(_ n: EvalNode) -> [SIMD3<Float>] {
        let layout = n.str("layout", "grid")
        let seed = n.num("seed", 1)
        var pts: [SIMD3<Float>] = []
        func pair(_ k: String, _ d: Double) -> (Double, Double) {
            if let a = n.props[k]?.doubles, a.count >= 2 { return (a[0], a[1]) }
            let v = n.num(k, d); return (v, v)
        }
        func dimension(_ key: String, default fallback: Double, minimum: Int = 0) -> Int? {
            let value = n.num(key, fallback)
            guard value.isFinite else { return nil }
            return try? SafeNumber.int(max(Double(minimum), value), key, in: minimum...SafeNumber.maxCount)
        }
        switch layout {
        case "scatter":
            guard let count = dimension("count", default: 100) else { return [] }
            let (w, d) = pair("area", 1000)
            for i in 0..<count {
                let x = (rand(Double(i) * 3 + seed * 17) - 0.5) * w
                let z = (rand(Double(i) * 3 + 1 + seed * 17) - 0.5) * d
                pts.append(SIMD3(Float(x), 0, Float(z)))
            }
        case "ring":
            guard let count = dimension("count", default: 12) else { return [] }
            let r = n.num("radius", 300)
            for i in 0..<count {
                let a = Double(i) / Double(max(count, 1)) * 2 * .pi
                pts.append(SIMD3(Float(cos(a) * r), 0, Float(sin(a) * r)))
            }
        case "points":
            for p in n.props["points"]?.array ?? [] {
                guard let d = p.doubles else { continue }
                if d.count >= 3 {
                    pts.append(SIMD3(Float(d[0]), Float(d[1]), Float(d[2])))
                } else if d.count == 2 {
                    pts.append(SIMD3(Float(d[0]), 0, Float(d[1])))
                }
            }
        default:
            guard let cols = dimension("cols", default: 10, minimum: 1),
                let rows = dimension("rows", default: 10, minimum: 1), cols <= SafeNumber.maxCount / rows
            else { return [] }
            let (sx, sz) = pair("spacing", 100)
            for r in 0..<rows {
                for c in 0..<cols {
                    pts.append(
                        SIMD3(
                            Float((Double(c) - Double(cols - 1) / 2) * sx), 0,
                            Float((Double(r) - Double(rows - 1) / 2) * sz)))
                }
            }
            let jitter = n.num("jitter", 0)
            if jitter > 0 {
                for i in pts.indices {
                    pts[i].x += Float((rand(Double(i) * 2 + seed * 31) - 0.5) * jitter * sx)
                    pts[i].z += Float((rand(Double(i) * 2 + 1 + seed * 31) - 0.5) * jitter * sz)
                }
            }
        }
        return pts
    }

    static func build(
        _ n: EvalNode, items: [[String: JSONValue]], evaluator: Evaluator, T: Double, duration: Double
    ) -> [Instance] {
        let pts = positions(n)
        let count = pts.count
        let seed = n.num("seed", 1)
        let weights = items.map { max($0["weight"]?.double ?? 1, 0) }
        let total = weights.reduce(0, +)
        var out = pts.enumerated().map { i, p -> Instance in
            var inst = Instance(pos: p)
            if items.count > 1, total > 0 {
                var x = rand(Double(i) * 7.31 + seed * 3.7) * total
                for (k, w) in weights.enumerated() { if x < w { inst.variant = k; break }; x -= w; inst.variant = k }
            }
            return inst
        }
        guard let spec = n.props["instance"]?.object, count > 0 else { return out }
        for (key, raw) in spec {
            guard let prop = try? Prop(json: raw) else { continue }
            var values: [JSONValue]
            switch prop {
            case .expr(let src):
                if key == "color" {
                    values = (0..<count).map {
                        evaluator.resolve(evaluator.expr.eval(src, t: n.t, T: T, i: $0, d: duration, n: count))
                    }
                } else {
                    guard let nums = evaluator.expr.evalBatch(src, t: n.t, T: T, d: duration, n: count) else {
                        continue
                    }
                    values = nums.map { $0.isFinite ? .number($0) : .null }
                }
            default:
                values = Array(repeating: evaluator.value(prop, t: n.t, T: T, duration: duration), count: count)
            }
            guard values.count == count else { continue }
            for (i, v) in values.enumerated() {
                switch key {
                case "x": out[i].pos.x += Float(v.double ?? 0)
                case "y": out[i].pos.y += Float(v.double ?? 0)
                case "z": out[i].pos.z += Float(v.double ?? 0)
                case "scale": out[i].scale *= Float(v.double ?? 1)
                case "opacity": out[i].opacity *= Float(v.double ?? 1)
                case "lit": out[i].lit = Float(v.double ?? 0)
                case "variant":
                    if let d = v.double, !items.isEmpty,
                        let variant = try? SafeNumber.clampedInt(d, "variant", to: 0...(items.count - 1))
                    {
                        out[i].variant = variant
                    }
                case "color": out[i].color = RGBA.parse(v)
                case "yaw", "rotation": out[i].yaw = Float(v.double ?? 0)
                case "visible": if v.bool == false { out[i].opacity = 0 }
                default: break
                }
            }
        }
        return out
    }
}
