import Foundation

/// A continuous performance of a recording. Sample different portions under
/// raised-cosine windows, so changing pressure doesn't repeat a take's attack.
public struct SoundTexture: Codable, Equatable, Sendable {
    public let curve: [[Double]]
    public let grain: Double
    public let density: Double
    public let peak: Double

    func render(_ source: Stereo, available: Double, dynamics: [(Double, Double)] = []) throws -> Stereo {
        guard (2...48).contains(curve.count), (0.006...0.18).contains(grain),
            (12...400).contains(density), grain * density <= 10, (-60 ... -1).contains(peak),
            source.count >= 96, curve.first?.first == 0
        else {
            throw ModelError.invalid(
                "Texture needs 2–48 points from 0, grain 0.006–0.18s, density 12–400/s, grain × density ≤10, peak −60…−1 dBFS and at least 2ms of audio."
            )
        }
        var end = -1.0
        for key in curve {
            guard (2...4).contains(key.count), key.allSatisfy(\.isFinite), key[0] > end,
                key[0] <= min(30, available) + 0.000001, (0...1).contains(key[1]),
                key.count < 3 || (-24...12).contains(key[2]), key.count < 4 || (-1...1).contains(key[3])
            else {
                throw ModelError.invalid(
                    "Use increasing [seconds, pressure 0–1, semitones −24…12, pan ±1] inside the scene, up to 30s.")
            }
            end = key[0]
        }
        guard end >= 0.01 else { throw ModelError.invalid("Use at least 10ms of movement.") }
        let rate = Stereo.rate
        var out = Stereo(count: Int((end * rate).rounded()))
        var rng = SoundSynth.SplitMix(seed: 1)
        var point = 0
        var centre = 0
        while centre < out.count {
            let t = Double(centre) / rate
            while point + 2 < curve.count && curve[point + 1][0] <= t { point += 1 }
            let a = curve[point], b = curve[point + 1]
            let f = (t - a[0]) / (b[0] - a[0])
            func value(_ i: Int) -> Double {
                (1 - f) * (a.count > i ? a[i] : 0) + f * (b.count > i ? b[i] : 0)
            }
            let pressure = value(1)
            defer {
                centre += max(1, Int(rate * (1 + 0.48 * rng.noise()) / (density * (0.4 + 0.6 * pressure))))
            }
            guard pressure > 0 else { continue }
            let speed = pow(2, (value(2) + rng.noise() * 1.4) / 12)
            let size = min(Int(grain * rate * (1 + 0.28 * rng.noise())), Int(Double(source.count - 2) / speed))
            let origin = rng.unit() * (Double(source.count - 2) - Double(size) * speed)
            let gain = pressure * (0.8 + 0.2 * rng.noise())
            let pan = value(3)
            let l = Float(gain * sqrt(max(0, 1 - pan))), r = Float(gain * sqrt(max(0, 1 + pan)))
            let start = centre - size / 2
            for i in max(0, -start)..<min(size, out.count - start) {
                let pos = origin + Double(i) * speed
                let j = Int(pos)
                let frac = Float(pos - Double(j))
                let w = Float(0.5 - 0.5 * cos(2 * .pi * Double(i) / Double(size)))
                out.l[start + i] += ((1 - frac) * source.l[j] + frac * source.l[j + 1]) * w * l
                out.r[start + i] += ((1 - frac) * source.r[j] + frac * source.r[j + 1]) * w * r
            }
        }
        // Overlapping grains can bleed into a zero-pressure span from either side.
        // Gate the summed print by the curve pressure itself so a declared rest is
        // genuinely silent, not just quieter.
        var gatePoint = 0
        for i in 0..<out.count {
            let t = Double(i) / rate
            while gatePoint + 2 < curve.count && curve[gatePoint + 1][0] <= t { gatePoint += 1 }
            let a = curve[gatePoint], b = curve[gatePoint + 1]
            let span = b[0] - a[0]
            let f = span > 0 ? max(0, min(1, (t - a[0]) / span)) : 1
            let pa = a.count > 1 ? a[1] : 0
            let pb = b.count > 1 ? b[1] : 0
            let pressure = max(0, (1 - f) * pa + f * pb)
            guard pressure < 0.06 else { continue }
            let x = pressure / 0.06
            let gain = Float(x * x * (3 - 2 * x))
            out.l[i] *= gain
            out.r[i] *= gain
        }
        // Keep a hard end in sync without introducing a discontinuity.
        for i in 0..<min(144, out.count / 2) {
            let g = Float(i) / Float(min(144, out.count / 2))
            out.l[i] *= g; out.r[i] *= g
            out.l[out.count - 1 - i] *= g; out.r[out.count - 1 - i] *= g
        }
        let maximum = out.peak
        guard maximum.isFinite, maximum > 0.00001 else {
            throw ModelError.invalid("Silent texture. Check source and pressure.")
        }
        let gain = min(SceneMix.ceiling, Float(pow(10, peak / 20))) / maximum
        for i in 0..<out.count { out.l[i] *= gain; out.r[i] *= gain }
        if !dynamics.isEmpty { apply(dynamics, to: &out) }
        if out.peak > SceneMix.ceiling { return SceneMix.master(out) }
        return out
    }

    /// Follows SoundPhrase.applyDynamics: linear interpolation clamped at the ends.
    private func apply(_ points: [(Double, Double)], to output: inout Stereo) {
        let sr = Stereo.rate
        var k = 0
        for i in 0..<output.count {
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
            output.l[i] *= fg
            output.r[i] *= fg
        }
    }
}
