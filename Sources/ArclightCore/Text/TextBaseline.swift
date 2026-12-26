import CoreText
import Foundation
import simd

/// Map already shaped type from line coordinates onto one cubic. The same distance
/// table drives the mesh, layout inspection and effect bounds, independent of zoom.
struct TextBaseline {
    // Uniformly spaced samples hold position.xy and the unit tangent.zw.
    let samples: [SIMD4<Float>]
    let length: Float
    let originX: Float
    let originY: Float
    let bend: Bool

    init?(_ n: EvalNode, layout: TextLayout) {
        guard let path = n.props["baseline"]?.object else { return nil }
        func point(_ key: String, _ fallback: SIMD2<Double>) -> SIMD2<Double> {
            guard let xy = path[key]?.doubles, xy.count == 2 else { return fallback }
            return SIMD2(xy[0], xy[1])
        }
        let a = point("from", .zero), d = point("to", SIMD2(600, 0))
        let b = point("c1", a + (d - a) / 3), c = point("c2", d - (d - a) / 3)
        let offset = path["offset"]?.double ?? 0
        guard abs(offset) <= 1e7, [a, b, c, d].allSatisfy({ abs($0.x) <= 1e7 && abs($0.y) <= 1e7 }) else {
            return nil
        }
        func position(_ t: Double) -> SIMD2<Double> {
            let v = 1 - t
            return a * (v * v * v) + b * (3 * v * v * t) + c * (3 * v * t * t) + d * (t * t * t)
        }

        // Integrate in double precision. A fixed subdivision count avoids changes
        // in flattening tolerance as an animated curve passes through a straight line.
        let steps = 512
        var distances = [0.0], last = a
        distances.reserveCapacity(steps + 1)
        for i in 1...steps {
            let p = position(Double(i) / Double(steps))
            distances.append(distances[i - 1] + simd_distance(p, last))
            last = p
        }
        let total = distances[steps]
        guard total > 1e-4 else { return nil }
        // Stay below Metal's 4 KB setVertexBytes limit. Inverting the cumulative
        // distance keeps equal advances equal even with very uneven controls.
        let intervals = 192
        var table = [SIMD4<Float>](), i = 1
        table.reserveCapacity(intervals + 1)
        for j in 0...intervals {
            let distance = total * Double(j) / Double(intervals)
            while i < steps && distances[i] < distance { i += 1 }
            let span = distances[i] - distances[i - 1]
            let f = span > 0 ? (distance - distances[i - 1]) / span : 0
            let t = (Double(i - 1) + f) / Double(steps), v = 1 - t
            let p = position(t)
            var tangent = (b - a) * (v * v) + (c - b) * (2 * v * t) + (d - c) * (t * t)
            if simd_length_squared(tangent) < 1e-16 {
                tangent = position(Double(i) / Double(steps)) - position(Double(i - 1) / Double(steps))
            }
            tangent = simd_length_squared(tangent) > 0 ? simd_normalize(tangent) : SIMD2(1, 0)
            table.append(SIMD4(Float(p.x), Float(p.y), Float(tangent.x), Float(tangent.y)))
        }
        samples = table
        length = Float(total)
        let align = n.str("align", "left")
        originX = Float(offset) + (align == "center" ? length / 2 : align == "right" ? length : 0)
        originY = n.str("valign", "top") == "top" ? Float(layout.capHeight) : 0
        bend = path["bend"]?.bool ?? true
    }

    var parameters: SIMD4<Float> { SIMD4(originX, originY, length, Float(samples.count - 1)) }

    // Mirrors curve_vs. Outside the curve continue along the end tangents so
    // animated type can enter and leave without popping or stacking at an end.
    func map(_ p: SIMD2<Float>, pivot: Float) -> SIMD2<Float> {
        let distance = originX + (bend ? p.x : pivot)
        let s = min(max(0, distance), length)
        let q = s / length * Float(samples.count - 1)
        let i = min(Int(q), samples.count - 2)
        let a = samples[i], b = samples[i + 1], f = a + (b - a) * (q - Float(i))
        var t = SIMD2(f.z, f.w)
        t = simd_length_squared(t) > 1e-8 ? simd_normalize(t) : SIMD2(a.z, a.w)
        return SIMD2(f.x, f.y) + t * (p.x + originX - s) + SIMD2(-t.y, t.x) * (p.y - originY)
    }

    func inkBounds(_ layout: TextLayout, _ n: EvalNode, onSlice: ((CGRect) -> Void)? = nil) -> CGRect? {
        var lo = SIMD2<Float>(repeating: .infinity), hi = -lo
        layout.forEachPlacedGlyph(n) { g, unit, _, clip in
            var glyph = g.glyph
            let ink = CTFontGetBoundingRectsForGlyphs(g.font, .default, &glyph, nil, 1)
            guard ink.width > 0, ink.height > 0 else { return }
            let center = unit * SIMD4(Float(g.x + ink.midX), Float(g.baseline - ink.midY), 0, 1)
            let radius =
                simd_abs(unit.columns.0) * Float(ink.width / 2) + simd_abs(unit.columns.1) * Float(ink.height / 2)
            let x0 = max(clip.x, center.x - radius.x), x1 = min(clip.z, center.x + radius.x)
            let y0 = max(clip.y, center.y - radius.y), y1 = min(clip.w, center.y + radius.y)
            guard x1 > x0, y1 > y0 else { return }
            let pivot = layout.pivotX(g, unit: unit)
            var previous: (SIMD2<Float>, SIMD2<Float>)?
            func include(_ at: Float) {
                let a = map(SIMD2(at, y0), pivot: pivot), b = map(SIMD2(at, y1), pivot: pivot)
                let lower = simd_min(a, b), upper = simd_max(a, b)
                lo = simd_min(lo, lower)
                hi = simd_max(hi, upper)
                guard let onSlice else { return }
                // A single enclosing rectangle also contains the empty space under
                // an arch. Keep narrow bounds along the warped glyph for collisions.
                if let previous {
                    let start = simd_min(lower, previous.0)
                    let size = simd_max(upper, previous.1) - start
                    onSlice(
                        CGRect(
                            x: CGFloat(start.x), y: CGFloat(start.y), width: CGFloat(size.x), height: CGFloat(size.y)))
                }
                previous = (lower, upper)
            }
            include(x0)
            if bend {
                let step = length / Float(samples.count - 1)
                let first = Int(min(Float(samples.count), max(0, ceil((x0 + originX) / step))))
                for j in first..<samples.count {
                    let x = Float(j) * step - originX
                    if x >= x1 { break }
                    if x > x0 { include(x) }
                }
            }
            include(x1)
        }
        guard lo.x.isFinite, hi.x.isFinite else { return nil }
        return CGRect(x: CGFloat(lo.x), y: CGFloat(lo.y), width: CGFloat(hi.x - lo.x), height: CGFloat(hi.y - lo.y))
    }
}
