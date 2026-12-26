extension Stereo {
    /// Linearly interpolate time/gain pairs, holding the endpoints outside the curve.
    mutating func applyDynamics(_ points: [(Double, Double)]) {
        guard !points.isEmpty, count > 0 else { return }
        let sr = Stereo.rate
        var k = 0
        for i in 0..<count {
            let t = Double(i) / sr
            while k + 2 < points.count && points[k + 1].0 <= t { k += 1 }
            let g: Double
            if t <= points[0].0 {
                g = points[0].1
            } else if t >= points[points.count - 1].0 {
                g = points[points.count - 1].1
            } else {
                let (t0, g0) = points[k], (t1, g1) = points[k + 1]
                let x = t1 > t0 ? max(0, min(1, (t - t0) / (t1 - t0))) : 1
                g = g0 + (g1 - g0) * x
            }
            let fg = Float(g)
            l[i] *= fg
            r[i] *= fg
        }
    }
}
