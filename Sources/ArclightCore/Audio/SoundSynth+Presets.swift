import Foundation

extension SoundSynth {
    struct RenderContext {
        let duration: Double
        let sr: Double
        let n: Int
        let k: Double
        var rng: SplitMix
        var out: [Float]

        init(duration: Double, sr: Double, pitch: Double, seed: UInt64) {
            self.duration = duration
            self.sr = sr
            self.n = Int(duration * sr)
            self.k = pow(2, pitch / 12)
            self.rng = SplitMix(seed: seed)
            self.out = [Float](repeating: 0, count: n)
        }

        func t(_ i: Int) -> Double { Double(i) / sr }
        func u(_ i: Int) -> Double { Double(i) / Double(max(1, n - 1)) }

        // Small seed-driven timbre variation so repeated cues are not bit-identical while a
        // given seed still renders deterministically. Magnitudes stay subtle to keep each
        // preset's spectral character.
        mutating func variation() -> Variation { Variation(&rng) }
    }

    struct Variation {
        let detune: Double
        let decay: Double
        let tilt: Double
        init(_ rng: inout SoundSynth.SplitMix) {
            detune = pow(2, (rng.unit() * 2 - 1) * 0.08 / 12)
            decay = 1 + (rng.unit() * 2 - 1) * 0.08
            tilt = rng.unit() * 2 - 1
        }
    }

    static func renderPreset(_ p: Preset, into c: inout RenderContext) {
        switch p {
        case .whoosh, .swipe: renderSweep(swipe: p == .swipe, into: &c)
        case .riser: renderRiser(into: &c)
        case .reverse: renderReverse(into: &c)
        case .impact, .boom, .hit: renderImpact(p, into: &c)
        case .pop: renderPop(into: &c)
        case .click, .tick: renderClick(tick: p == .tick, into: &c)
        case .blip, .beep: renderBlipBeep(blip: p == .blip, into: &c)
        case .ding, .chime, .sparkle: renderChime(p, into: &c)
        case .success, .error: renderDualNote(success: p == .success, into: &c)
        case .glitch: renderGlitch(into: &c)
        case .typing: renderTyping(into: &c)
        case .drop: renderDrop(into: &c)
        case .bloop: renderBloop(into: &c)
        case .sub: renderSub(into: &c)
        case .pad: renderPad(into: &c)
        case .bell: renderBell(into: &c)
        }
    }

    private static func renderSweep(swipe: Bool, into c: inout RenderContext) {
        var f = SVF()
        let lo = (swipe ? 900 : 350) * c.k, hi = (swipe ? 5000 : 2600) * c.k
        for i in 0..<c.n {
            let x = c.u(i)
            let sweep = sin(.pi * min(1, x * 1.15))
            f.cutoff(lo + (hi - lo) * sweep, sr: c.sr, q: 2.2)
            let env = pow(sin(.pi * pow(x, 0.8)), 2.2)
            c.out[i] = Float(f.band(c.rng.noise()) * env)
        }
    }

    private static func renderRiser(into c: inout RenderContext) {
        var f = SVF()
        var ph = 0.0, ph2 = 0.0
        for i in 0..<c.n {
            let x = c.u(i)
            f.cutoff((400 + 7000 * x * x) * c.k, sr: c.sr, q: 1.5)
            let freq = (110 * pow(8, x)) * c.k
            ph += freq / c.sr; ph2 += freq * 1.007 / c.sr
            let tone = (blSaw(ph, freq / c.sr) + blSaw(ph2, freq * 1.007 / c.sr)) * 0.25
            c.out[i] = Float((f.band(c.rng.noise()) * 0.8 + tone * 0.6) * pow(x, 1.6))
        }
    }

    private static func renderReverse(into c: inout RenderContext) {
        var f = SVF()
        for i in 0..<c.n {
            let x = c.u(i)
            f.cutoff(9000 * c.k, sr: c.sr, q: 0.7)
            let env = pow(x, 3) * (x > 0.985 ? (1 - x) / 0.015 : 1)
            c.out[i] = Float(f.high(c.rng.noise()) * env)
        }
    }

    private static func renderImpact(_ p: Preset, into c: inout RenderContext) {
        let big = p != .hit
        var ph = 0.0
        var f = SVF(), f2 = SVF()
        f2.cutoff(900 * c.k, sr: c.sr, q: 0.9)
        let decay = p == .boom ? 2.2 : p == .impact ? 3.5 : 18
        for i in 0..<c.n {
            let tt = c.t(i)
            let freq =
                (p == .boom
                    ? 28 + 70 * exp(-tt * 6) : p == .impact ? 40 + 120 * exp(-tt * 14) : 70 + 180 * exp(-tt * 30))
                * c.k
            ph += freq / c.sr
            let body = sin(2 * .pi * ph) * exp(-tt * decay)
            f.cutoff((big ? 2500 : 4000) * c.k, sr: c.sr, q: 0.8)
            let crack = f.low(c.rng.noise()) * exp(-tt * (big ? 25 : 60)) * (big ? 0.9 : 0.6)
            let tail = big ? f2.band(c.rng.noise()) * 0.12 * exp(-tt * 2.5) : 0
            c.out[i] = Float(tanh((body * 1.3 + crack + tail) * 1.4))
        }
    }

    private static func renderPop(into c: inout RenderContext) {
        let vary = c.variation()
        var ph = 0.0
        for i in 0..<c.n {
            let x = c.u(i)
            ph += (220 + 900 * exp(-x * 9 * vary.decay)) * c.k * vary.detune / c.sr
            c.out[i] = Float(sin(2 * .pi * ph) * pow(1 - x, 2.5) * min(1, c.t(i) / 0.002))
        }
    }

    private static func renderClick(tick: Bool, into c: inout RenderContext) {
        var f = SVF()
        var ph = 0.0
        for i in 0..<c.n {
            let tt = c.t(i)
            f.cutoff((tick ? 6000 : 3000) * c.k, sr: c.sr, q: 3)
            ph += (tick ? 3200 : 1800) * c.k / c.sr
            let env = exp(-tt * (tick ? 900 : 250))
            c.out[i] = Float((f.band(c.rng.noise()) * 0.7 + sin(2 * .pi * ph) * 0.5) * env)
        }
    }

    private static func renderBlipBeep(blip: Bool, into c: inout RenderContext) {
        let vary = c.variation()
        var ph = 0.0
        let freq = (blip ? 1320 : 880) * c.k * vary.detune
        for i in 0..<c.n {
            let x = c.u(i)
            ph += freq * (blip ? 1 + 0.25 * (1 - x) : 1) / c.sr
            let shape = blip ? sin(2 * .pi * ph) : tanh(sin(2 * .pi * ph) * 2.5) * 0.7
            let env = blip ? pow(1 - x, 2) : min(1, c.t(i) / 0.005) * min(1, (1 - x) * 12)
            c.out[i] = Float(shape * env)
        }
    }

    private static func renderChime(_ p: Preset, into c: inout RenderContext) {
        let vary = c.variation()
        let partials: [(Double, Double, Double)] =
            p == .chime
            ? [(1, 1, 1.6), (2.76, 0.5, 2.4), (5.4, 0.25, 3.5), (8.93, 0.12, 5)]
            : [(1, 1, 3), (2.0, 0.6, 4), (3.01, 0.35, 6), (4.17, 0.2, 9), (5.43, 0.12, 12)]
        let strikes: [(at: Double, f: Double)]
        if p == .sparkle {
            var s: [(Double, Double)] = []
            var at = 0.0
            while at < c.duration * 0.75 {
                s.append((at, (1800 + c.rng.unit() * 2600) * c.k * vary.detune))
                at += 0.04 + c.rng.unit() * 0.1
            }
            strikes = s
        } else {
            strikes = [(0, (p == .chime ? 1046.5 : 1568) * c.k * vary.detune)]
        }
        let nyquist = c.sr * 0.45
        for s in strikes {
            let start = Int(s.at * c.sr)
            let amp = p == .sparkle ? 0.35 + c.rng.unit() * 0.3 : 1
            for i in start..<c.n {
                let tt = c.t(i - start)
                var v = 0.0
                for (j, partial) in partials.enumerated() {
                    let f = s.f * partial.0
                    guard f < nyquist else { continue }
                    let a = partial.1 * (1 + vary.tilt * 0.1 * Double(j))
                    v += sin(2 * .pi * f * tt) * a * exp(-tt * partial.2 * vary.decay * (p == .sparkle ? 3 : 1))
                }
                c.out[i] += Float(v * amp * min(1, tt / 0.001))
            }
        }
    }

    private static func renderDualNote(success: Bool, into c: inout RenderContext) {
        let vary = c.variation()
        let notes: [Double] = (success ? [783.99, 1174.66] : [196, 174.6]).map { $0 * vary.detune }
        let len = c.duration / 2
        for (j, base) in notes.enumerated() {
            let start = Int(Double(j) * len * (success ? 0.6 : 0.9) * c.sr)
            var ph = 0.0
            let dt = base * c.k / c.sr
            for i in start..<c.n {
                let tt = c.t(i - start)
                ph += dt
                let wave = success ? sin(2 * .pi * ph) + 0.3 * sin(4 * .pi * ph) : tanh(blSaw(ph, dt) * 3) * 0.6
                let env = min(1, tt / 0.004) * exp(-tt * (success ? 6 : 9) * vary.decay)
                c.out[i] += Float(wave * env)
            }
        }
    }

    private static func renderGlitch(into c: inout RenderContext) {
        var i = 0
        while i < c.n {
            let len = Int((0.015 + c.rng.unit() * 0.06) * c.sr)
            let on = c.rng.unit() > 0.3
            let freq = (200 + c.rng.unit() * 2000) * c.k
            let crush = 1 + Int(c.rng.unit() * 24)
            var held = 0.0
            for j in 0..<min(len, c.n - i) where on {
                if j % crush == 0 { held = c.rng.unit() > 0.5 ? c.rng.noise() : sin(2 * .pi * freq * c.t(j)) }
                c.out[i + j] = Float(held * 0.8 * (1 - c.u(i + j) * 0.5))
            }
            i += len
        }
    }

    private static func renderTyping(into c: inout RenderContext) {
        var at = 0.0
        while at < c.duration - 0.02 {
            let start = Int(at * c.sr)
            let tone = (1500 + c.rng.unit() * 1500) * c.k
            var f = SVF()
            f.cutoff(tone, sr: c.sr, q: 4)
            let amp = 0.4 + c.rng.unit() * 0.6
            for j in 0..<Int(0.025 * c.sr) where start + j < c.n {
                c.out[start + j] += Float(f.band(c.rng.noise()) * amp * exp(-c.t(j) * 280))
            }
            at += 0.06 + c.rng.unit() * 0.11
        }
    }

    private static func renderDrop(into c: inout RenderContext) {
        let vary = c.variation()
        var ph = 0.0
        for i in 0..<c.n {
            let x = c.u(i)
            ph += (1400 * pow(0.06, x)) * c.k * vary.detune / c.sr
            c.out[i] = Float(sin(2 * .pi * ph) * (1 - x) * min(1, c.t(i) / 0.01))
        }
    }

    private static func renderBloop(into c: inout RenderContext) {
        let vary = c.variation()
        var ph = 0.0
        for i in 0..<c.n {
            let x = c.u(i)
            ph += (150 + 270 * exp(-x * 7 * vary.decay)) * c.k * vary.detune / c.sr
            let env = min(1, c.t(i) / 0.014) * pow(1 - x, 1.6)
            c.out[i] = Float((sin(2 * .pi * ph) + 0.12 * sin(4 * .pi * ph)) * env)
        }
    }

    private static func renderSub(into c: inout RenderContext) {
        let vary = c.variation()
        var ph = 0.0
        for i in 0..<c.n {
            let x = c.u(i)
            ph += (48 + 22 * exp(-x * 10)) * c.k * vary.detune / c.sr
            c.out[i] = Float(tanh(sin(2 * .pi * ph) * 1.4) * min(1, c.t(i) / 0.012) * pow(1 - x, 2))
        }
    }

    private static func renderPad(into c: inout RenderContext) {
        let vary = c.variation()
        let notes = [110.0, 164.81, 220, 261.63, 329.63].map { $0 * c.k * vary.detune }
        var phases = [Double](repeating: 0, count: notes.count * 2)
        var f = SVF()
        f.cutoff(900 * c.k, sr: c.sr, q: 0.6)
        let edge = min(c.duration * 0.4, 1.5)
        for i in 0..<c.n {
            var v = 0.0
            for (j, note) in notes.enumerated() {
                phases[j * 2] += note / c.sr; phases[j * 2 + 1] += note * 1.004 / c.sr
                v += (sin(2 * .pi * phases[j * 2]) + sin(2 * .pi * phases[j * 2 + 1])) / Double(j + 2)
            }
            let tt = c.t(i)
            let env = min(1, tt / edge) * min(1, (c.duration - tt) / edge)
            c.out[i] = Float(f.low(v) * env * env)
        }
    }

    private static func renderBell(into c: inout RenderContext) {
        let vary = c.variation()
        let base = 261.63 * c.k * vary.detune
        let nyquist = c.sr * 0.45
        for i in 0..<c.n {
            let tt = c.t(i)
            var v = 0.0
            for (j, partial) in [(1.0, 1.0, 1.6), (2.0, 0.35, 2.6), (2.76, 0.18, 4.0), (4.07, 0.06, 7.0)]
                .enumerated()
            {
                let f = base * partial.0
                guard f < nyquist else { continue }
                let a = partial.1 * (1 + vary.tilt * 0.1 * Double(j))
                v += sin(2 * .pi * f * tt) * a * exp(-tt * partial.2 * vary.decay)
            }
            c.out[i] = Float(v * min(1, tt / 0.012))
        }
    }
}
