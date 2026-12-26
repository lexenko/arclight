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
        case .rotor: renderRotor(into: &c)
        case .drag: renderDrag(into: &c)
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
        case .swell: renderSwell(into: &c)
        case .vacuum: renderVacuum(into: &c)
        case .tension: renderTension(into: &c)
        case .horizon: renderHorizon(into: &c)
        case .heartbeat: renderHeartbeat(into: &c)
        case .braam: renderBraam(into: &c)
        case .chalk, .slate: renderStroke(chalk: p == .chalk, into: &c)
        case .breath: renderBreath(into: &c)
        case .bowl: renderBowl(into: &c)
        case .wind: renderWind(into: &c)
        case .rain: renderRain(into: &c)
        case .night: renderNight(into: &c)
        case .clockwork: renderClockwork(into: &c)
        case .thunder: renderThunder(into: &c)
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

    // A quiet parallel pair of harmonics of the octave above the bass. Raise deeper
    // fundamentals by another octave as needed, keeping the pair phase-locked through slides.
    private struct BassHarmonics {
        let radians: Double

        init(_ fundamental: Double) {
            let octave = max(1, exp2(ceil(log2(90 / fundamental))))
            radians = 2 * .pi * octave
        }

        func sample(_ phase: Double) -> Double {
            let angle = radians * phase
            return sin(2 * angle) + 0.5 * sin(3 * angle)
        }
    }

    private static func renderImpact(_ p: Preset, into c: inout RenderContext) {
        let big = p != .hit
        let harmonics = BassHarmonics(28 * c.k)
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
            let env = exp(-tt * decay)
            let body = sin(2 * .pi * ph) * env
            f.cutoff((big ? 2500 : 4000) * c.k, sr: c.sr, q: 0.8)
            let crack = f.low(c.rng.noise()) * exp(-tt * (big ? 25 : 60)) * (big ? 0.9 : 0.6)
            let tail = big ? f2.band(c.rng.noise()) * 0.12 * exp(-tt * 2.5) : 0
            let bass = p == .boom ? 0.14 * env * min(1, tt / 0.18) * harmonics.sample(ph) : 0
            c.out[i] = Float(tanh((body * 1.3 + crack + tail) * 1.4) + bass)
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
        let harmonics = BassHarmonics(48 * c.k)
        let vary = c.variation()
        var ph = 0.0
        for i in 0..<c.n {
            let x = c.u(i)
            ph += (48 + 22 * exp(-x * 10)) * c.k * vary.detune / c.sr
            let body = tanh(sin(2 * .pi * ph) * 1.4) + 0.085 * harmonics.sample(ph)
            c.out[i] = Float(body * min(1, c.t(i) / 0.012) * pow(1 - x, 2))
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

    private static func renderSwell(into c: inout RenderContext) {
        let vary = c.variation()
        // Minor ninth cinematic voicing (D2, A2, D3, F3, A3, E4) transposed by pitch.
        let freqs = [73.42, 110.0, 146.83, 174.61, 220.0, 329.63].map { $0 * c.k * vary.detune }
        var phases = [Double](repeating: 0, count: freqs.count * 2)
        var flt = SVF()
        let peakPos = 0.72
        for i in 0..<c.n {
            let x = c.u(i)
            let rise = x < peakPos ? pow(x / peakPos, 1.9) : pow(max(0, (1.0 - x) / (1.0 - peakPos)), 1.4)
            let cut = (260 + 2800 * rise) * c.k
            flt.cutoff(cut, sr: c.sr, q: 0.85)
            var v = 0.0
            for (j, f) in freqs.enumerated() {
                let dtA = f / c.sr, dtB = (f * 1.0055) / c.sr
                phases[j * 2] += dtA; phases[j * 2 + 1] += dtB
                let saw = blSaw(phases[j * 2], dtA) + blSaw(phases[j * 2 + 1], dtB)
                let body = sin(2 * .pi * phases[j * 2])
                v += (saw * 0.45 + body * 0.55) / Double(j + 2)
            }
            c.out[i] = Float(tanh(flt.low(v) * 1.4) * rise)
        }
    }

    private static func renderVacuum(into c: inout RenderContext) {
        let vary = c.variation()
        var air = SVF(), subFlt = SVF()
        var ph = 0.0
        for i in 0..<c.n {
            let x = c.u(i)
            let suck = pow(x, 2.8)
            let cutOff = x > 0.96 ? max(0, (1.0 - x) / 0.04) : 1.0
            air.cutoff((2400 - 2050 * x * x) * c.k, sr: c.sr, q: 1.4)
            let f = (120 * pow(0.32, x)) * c.k * vary.detune
            ph += f / c.sr
            subFlt.cutoff(240, sr: c.sr, q: 0.7)
            let n = air.band(c.rng.noise()) * 0.65 + subFlt.low(sin(2 * .pi * ph)) * 0.75
            c.out[i] = Float(tanh(n * 1.4) * suck * cutOff)
        }
    }

    private static func renderTension(into c: inout RenderContext) {
        let vary = c.variation()
        let base = 65.41 * c.k * vary.detune
        var ph0 = 0.0, ph1 = 0.0, bow = 0.0, bow2 = 0.0
        var flt = SVF(), shimmer = SVF()
        let edge = min(c.duration * 0.28, 1.2)
        for i in 0..<c.n {
            let tt = c.t(i), x = c.u(i)
            let env = min(1, tt / edge) * min(1, (c.duration - tt) / edge)
            let pulse = 0.7 + 0.3 * sin(2 * .pi * 0.85 * tt)
            ph0 += base / c.sr
            ph1 += (base * 1.012) / c.sr
            let bowFreq = base * 7.04 * (1 + 0.015 * x)
            bow += bowFreq / c.sr
            bow2 += (bowFreq * 1.007) / c.sr
            flt.cutoff((220 + 520 * x) * c.k, sr: c.sr, q: 1.1)
            shimmer.cutoff(min(4800, bowFreq * 1.4), sr: c.sr, q: 3.5)
            let low = sin(2 * .pi * ph0) + sin(2 * .pi * ph1) * 0.85
            let metal = shimmer.band(
                blSaw(bow, bowFreq / c.sr) + blSaw(bow2, bowFreq * 1.007 / c.sr) + c.rng.noise() * 0.25)
            c.out[i] = Float(tanh((flt.low(low) * 0.65 * pulse + metal * 0.24 * pow(x, 0.7)) * 1.3) * env)
        }
    }

    private static func renderHorizon(into c: inout RenderContext) {
        let vary = c.variation()
        let freqs = [55.0, 82.41, 110.0, 164.81, 220.0, 329.63].map { $0 * c.k * vary.detune }
        var phases = [Double](repeating: 0, count: freqs.count)
        var halo = SVF(), lowF = SVF()
        let edge = min(c.duration * 0.35, 1.8)
        for i in 0..<c.n {
            let tt = c.t(i)
            let env = min(1, tt / edge) * min(1, (c.duration - tt) / edge)
            let swell = 0.5 - 0.5 * cos(.pi * c.u(i))
            var v = 0.0
            for (j, f) in freqs.enumerated() {
                phases[j] += f * (1 + 0.0015 * sin(2 * .pi * 0.12 * tt + Double(j))) / c.sr
                v += sin(2 * .pi * phases[j]) / Double(j + 1)
            }
            lowF.cutoff((340 + 480 * swell) * c.k, sr: c.sr, q: 0.7)
            halo.cutoff((1400 + 900 * swell) * c.k, sr: c.sr, q: 1.6)
            let air = halo.band(c.rng.noise()) * 0.08 * swell
            c.out[i] = Float(tanh((lowF.low(v) * 0.9 + air) * 1.2) * env)
        }
    }

    private static func renderHeartbeat(into c: inout RenderContext) {
        let vary = c.variation()
        // Keep the original 50 bpm. Only start another pair when both attacks fit.
        let spacing = min(0.28, c.duration * 0.5)
        let lead = min(0.06, c.duration * 0.1)
        let period = Int(1.2 * c.sr)
        let pairLength = Int((lead + spacing + 0.1) * c.sr)
        for pair in stride(from: 0, through: max(0, c.n - pairLength), by: period) {
            let strength = 1 + 0.04 * c.rng.noise()
            for (offset, gain, hz) in [(lead, 1.0, 56.0), (lead + spacing, 0.62, 46.0)] {
                let start = pair + Int(offset * c.sr)
                let base = hz * c.k * vary.detune
                let harmonics = BassHarmonics(base)
                var ph = 0.0, flt = SVF()
                flt.cutoff(135 * c.k, sr: c.sr, q: 0.9)
                for i in start..<min(c.n, start + Int(0.45 * c.sr)) {
                    let dt = c.t(i - start)
                    ph += (base + 34 * exp(-dt * 24) * c.k * vary.detune) / c.sr
                    let env = min(1, dt / 0.012) * exp(-dt * 11.5 * vary.decay) * min(1, (0.45 - dt) / 0.025)
                    let body = sin(2 * .pi * ph) + 0.35 * sin(4 * .pi * ph)
                    let pulse = flt.low(body * env) + 0.12 * harmonics.sample(ph) * env
                    c.out[i] += Float(pulse * gain * strength)
                }
            }
        }
        for i in 0..<c.n {
            c.out[i] = tanh(c.out[i] * 1.6)
        }
    }

    private static func renderBraam(into c: inout RenderContext) {
        let vary = c.variation()
        let base = 46.25 * c.k * vary.detune
        let harmonics = BassHarmonics(base)
        let detunes = [0.996, 1.0, 1.0045, 2.002]
        var phases = [Double](repeating: 0, count: detunes.count)
        var flt = SVF()
        for i in 0..<c.n {
            let tt = c.t(i), x = c.u(i)
            let atk = min(1, tt / 0.085)
            let decay = pow(max(0, 1.0 - x), 1.35)
            let env = atk * decay
            let cut = (260 + 1850 * pow(max(0, 1.0 - x), 1.8) * atk) * c.k
            flt.cutoff(cut, sr: c.sr, q: 1.25)
            var v = 0.0
            for (j, mult) in detunes.enumerated() {
                let f = base * mult
                let dt = f / c.sr
                phases[j] += dt
                v += blSaw(phases[j], dt) * (j == 3 ? 0.38 : 0.72)
            }
            let sub = sin(2 * .pi * phases[1]) * 0.9 - 0.045 * harmonics.sample(phases[1])
            let grit = c.rng.noise() * exp(-tt * 9.0) * 0.14
            c.out[i] = Float(tanh((flt.low(v + grit) * 0.75 + sub * 0.55) * 1.55) * env)
        }
    }
}
