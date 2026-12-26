import Foundation

extension SoundSynth {
    static func renderPop(into c: inout RenderContext) {
        let vary = c.variation()
        var ph = 0.0
        for i in 0..<c.n {
            let x = c.u(i)
            ph += (220 + 900 * exp(-x * 9 * vary.decay)) * c.k * vary.detune / c.sr
            c.out[i] = Float(sin(2 * .pi * ph) * pow(1 - x, 2.5) * min(1, c.t(i) / 0.002))
        }
    }

    static func renderClick(tick: Bool, into c: inout RenderContext) {
        var f = SVF()
        var ph = 0.0
        let step = (tick ? 3200.0 : 1800) * c.k / c.sr
        f.cutoff((tick ? 6000 : 3000) * c.k, sr: c.sr, q: 3)
        for i in 0..<c.n {
            let tt = c.t(i)
            ph += step
            let env = exp(-tt * (tick ? 900 : 250))
            c.out[i] = Float((f.band(c.rng.noise()) * 0.7 + sin(2 * .pi * ph) * 0.5) * env)
        }
    }

    static func renderBlipBeep(blip: Bool, into c: inout RenderContext) {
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

    private typealias Partial = (ratio: Double, gain: Double, decay: Double)

    static func renderChime(_ preset: Preset, into c: inout RenderContext) {
        let vary = c.variation()
        let partials: [Partial]
        switch preset {
        case .bell: partials = [(1, 1, 1.6), (2, 0.35, 2.6), (2.76, 0.18, 4), (4.07, 0.06, 7)]
        case .chime: partials = [(1, 1, 1.6), (2.76, 0.5, 2.4), (5.4, 0.25, 3.5), (8.93, 0.12, 5)]
        default: partials = [(1, 1, 3), (2, 0.6, 4), (3.01, 0.35, 6), (4.17, 0.2, 9), (5.43, 0.12, 12)]
        }

        // Draw every strike time and pitch before levels to preserve the seeded sequence.
        var strikes: [(at: Double, frequency: Double)] = []
        if preset == .sparkle {
            var at = 0.0
            while at < c.duration * 0.75 {
                strikes.append((at, (1800 + c.rng.unit() * 2600) * c.k * vary.detune))
                at += 0.04 + c.rng.unit() * 0.1
            }
        } else {
            let base = preset == .bell ? 261.63 : (preset == .chime ? 1046.5 : 1568)
            strikes.append((0, base * c.k * vary.detune))
        }

        let attack = preset == .bell ? 0.012 : 0.001
        let damping = preset == .sparkle ? 3.0 : 1
        for strike in strikes {
            let start = Int(strike.at * c.sr)
            let gain = preset == .sparkle ? 0.35 + c.rng.unit() * 0.3 : 1
            let tones = partials.enumerated().compactMap {
                j, partial -> (radians: Double, gain: Double, decay: Double)? in
                let f = strike.frequency * partial.ratio
                guard f < c.sr * 0.45 else { return nil }
                return (2 * .pi * f, partial.gain * (1 + vary.tilt * 0.1 * Double(j)), partial.decay)
            }
            for i in start..<c.n {
                let t = c.t(i - start)
                var sample = 0.0
                for tone in tones {
                    sample += sin(tone.radians * t) * tone.gain * exp(-t * tone.decay * vary.decay * damping)
                }
                c.out[i] += Float(sample * gain * min(1, t / attack))
            }
        }
    }

    static func renderDualNote(success: Bool, into c: inout RenderContext) {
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

    static func renderGlitch(into c: inout RenderContext) {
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

    static func renderTyping(into c: inout RenderContext) {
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

    static func renderDrop(into c: inout RenderContext) {
        let vary = c.variation()
        var ph = 0.0
        for i in 0..<c.n {
            let x = c.u(i)
            ph += (1400 * pow(0.06, x)) * c.k * vary.detune / c.sr
            c.out[i] = Float(sin(2 * .pi * ph) * (1 - x) * min(1, c.t(i) / 0.01))
        }
    }

    static func renderBloop(into c: inout RenderContext) {
        let vary = c.variation()
        var ph = 0.0
        for i in 0..<c.n {
            let x = c.u(i)
            ph += (150 + 270 * exp(-x * 7 * vary.decay)) * c.k * vary.detune / c.sr
            let env = min(1, c.t(i) / 0.014) * pow(1 - x, 1.6)
            c.out[i] = Float((sin(2 * .pi * ph) + 0.12 * sin(4 * .pi * ph)) * env)
        }
    }
}
