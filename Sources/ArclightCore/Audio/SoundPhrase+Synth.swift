import Foundation

extension SoundPhrase {
    /// Sustained, polyphonic cinematic voices synthesized natively at any gate duration.
    public enum SynthVoice: String, CaseIterable, Sendable {
        case strings, brass, drone, organ, choir, felt

        public var defaultDuration: Double {
            switch self {
            case .strings: return 3.2
            case .brass: return 2.8
            case .drone: return 6.0
            case .organ: return 3.0
            case .choir: return 3.6
            case .felt: return 4.2
            }
        }

        public var defaultAttack: Double {
            switch self {
            case .strings: return 0.28
            case .brass: return 0.22
            case .drone: return 0.70
            case .organ: return 0.045
            case .choir: return 0.45
            case .felt: return 0.008
            }
        }

        public var releaseDuration: Double {
            switch self {
            case .strings: return 0.65
            case .brass: return 0.50
            case .drone: return 1.25
            case .organ: return 0.32
            case .choir: return 0.85
            case .felt: return 0.90
            }
        }

        public var pitchRange: ClosedRange<Double> {
            switch self {
            case .strings: return 36...88
            case .brass: return 28...76
            case .drone: return 24...64
            case .organ: return 31...88
            case .choir: return 45...84
            case .felt: return 28...96
            }
        }
    }

    /// Effort is the expressive 0…1 axis. Peak dBFS maps onto it unless a phrase overrides it.
    static func renderSynthNote(
        _ voice: SynthVoice, midi: Double, gateSeconds: Double, attackSeconds: Double?, seed: UInt64,
        effort: Double = 0.6, glideFrom: Double? = nil, glideSeconds: Double = 0, translate: String? = nil
    ) -> Stereo {
        let sr = Stereo.rate
        let freq = 440.0 * pow(2.0, (midi - 69.0) / 12.0)
        let v = min(1.0, max(0.0, effort))
        let hold = max(0.05, gateSeconds > 0 ? gateSeconds : voice.defaultDuration)
        let release = voice.releaseDuration
        let total = hold + release
        let n = max(2, Int((total * sr).rounded()))
        let holdSamples = Int((hold * sr).rounded())
        let attack = max(0.004, min(hold * 0.92, attackSeconds ?? voice.defaultAttack))
        let attackSamples = max(1, Int((attack * sr).rounded()))
        var out = Stereo(count: n)
        var rng = SoundSynth.SplitMix(seed: seed &+ UInt64((midi * 100).rounded()) &* 2654435761)
        let glideSamples = max(1, Int((glideSeconds * sr).rounded()))
        let glideDelta = glideFrom.map { $0 - midi } ?? 0
        let useGlide = glideFrom != nil && glideSeconds > 0 && abs(glideDelta) > 0.0001
        func glide(_ i: Int) -> Double {
            guard useGlide, i < glideSamples else { return 1 }
            let u = Double(i) / Double(glideSamples)
            let s = u * u * (3 - 2 * u)
            return pow(2.0, glideDelta * s / 12.0)
        }

        switch voice {
        case .strings:
            renderStrings(
                freq: freq, n: n, holdSamples: holdSamples, attackSamples: attackSamples, sr: sr, effort: v,
                glide: glide, rng: &rng, into: &out)
        case .brass:
            renderBrass(
                freq: freq, n: n, holdSamples: holdSamples, attackSamples: attackSamples, sr: sr, effort: v,
                glide: glide, rng: &rng, into: &out)
        case .drone:
            renderDrone(
                freq: freq, n: n, holdSamples: holdSamples, attackSamples: attackSamples, sr: sr, effort: v,
                glide: glide, rng: &rng, into: &out)
        case .organ:
            renderOrgan(
                freq: freq, n: n, holdSamples: holdSamples, attackSamples: attackSamples, sr: sr, effort: v,
                glide: glide, rng: &rng, into: &out)
        case .choir:
            renderChoir(
                freq: freq, n: n, holdSamples: holdSamples, attackSamples: attackSamples, sr: sr, effort: v,
                glide: glide, rng: &rng, into: &out)
        case .felt:
            renderFelt(
                freq: freq, midi: midi, n: n, holdSamples: holdSamples, attackSamples: attackSamples, sr: sr,
                effort: v, glide: glide, rng: &rng, into: &out)
        }
        addEarlyReflections(&out)
        if translate == "small" { applySmallSpeaker(&out) }
        return out
    }

    private static func envelope(_ i: Int, hold: Int, total: Int, attack: Int) -> Double {
        let a: Double
        if i < attack {
            let x = Double(i) / Double(max(1, attack))
            a = 0.5 - 0.5 * cos(.pi * x)
        } else {
            a = 1.0
        }
        let r: Double
        if i <= hold {
            r = 1.0
        } else {
            let rem = max(1, total - hold)
            let x = min(1.0, Double(i - hold) / Double(rem))
            r = pow(1.0 - x, 1.8)
        }
        return a * r
    }

    private static func renderStrings(
        freq: Double, n: Int, holdSamples: Int, attackSamples: Int, sr: Double, effort v: Double,
        glide: (Int) -> Double, rng: inout SoundSynth.SplitMix, into out: inout Stereo
    ) {
        let cents: [Double] = [-11.5, -4.5, 0.0, 5.0, 12.0]
        let pans: [Double] = [-0.68, -0.32, 0.0, 0.34, 0.68]
        let vibRates: [Double] = [4.7, 5.1, 5.35, 4.95, 5.5]
        var phases = cents.map { _ in rng.unit() }
        var vibPhases = cents.map { _ in rng.unit() * 2 * .pi }
        var subPhase = rng.unit()
        var fltL = SoundSynth.SVF(), fltR = SoundSynth.SVF()
        var bodyL = SoundSynth.SVF(), bodyR = SoundSynth.SVF()
        // Effort opens the bow: softer notes are darker and more intimate, louder notes bloom.
        let cutScale = pow(2.0, 2.7 * (v - 0.5))
        let baseCut = min(3600.0, max(480.0, freq * 3.2)) * cutScale
        let openCut = min(5200.0, max(900.0, freq * 5.8)) * cutScale
        bodyL.cutoff(min(900.0, max(240.0, freq * 1.6)), sr: sr, q: 0.7)
        bodyR.cutoff(min(900.0, max(240.0, freq * 1.6)), sr: sr, q: 0.7)
        let drive = 0.55 + 1.25 * v
        let bowNoise = 0.008 + 0.036 * v
        let bodyMix = 0.34 - 0.12 * v
        let subTilt = 1.25 - 0.45 * v

        for i in 0..<n {
            let t = Double(i) / sr
            let env = envelope(i, hold: holdSamples, total: n, attack: attackSamples)
            let vibDepth = min(1.0, max(0.0, (t - 0.28) / 0.55)) * 0.0052
            let gf = glide(i)
            let bowAir = rng.noise() * bowNoise * min(1.0, t / 0.08)
            var sumL = 0.0, sumR = 0.0
            for k in 0..<cents.count {
                vibPhases[k] += 2 * .pi * vibRates[k] / sr
                let detune = pow(2.0, cents[k] / 1200.0) * (1.0 + sin(vibPhases[k]) * vibDepth)
                let f = freq * detune * gf
                let dt = f / sr
                phases[k] += dt
                if phases[k] >= 1.0 { phases[k] -= 1.0 }
                let s = SoundSynth.blSaw(phases[k], dt) * 0.72 + sin(2 * .pi * phases[k]) * 0.28
                let p = pans[k]
                sumL += s * sqrt(0.5 * (1.0 - p))
                sumR += s * sqrt(0.5 * (1.0 + p))
            }
            // Subtle warm cello octave foundation on mid/low registers.
            subPhase += (freq * 0.5 * gf) / sr
            if subPhase >= 1.0 { subPhase -= 1.0 }
            let subWeight = (freq < 440 ? 0.22 : 0.08) * subTilt
            let sub = sin(2 * .pi * subPhase) * subWeight
            let cut = min(9000, max(180, baseCut + (openCut - baseCut) * pow(env, 1.3)))
            fltL.cutoff(cut, sr: sr, q: 0.78)
            fltR.cutoff(cut, sr: sr, q: 0.78)
            let rawL = (sumL / Double(cents.count)) + sub + bowAir
            let rawR = (sumR / Double(cents.count)) + sub - bowAir * 0.8
            let warmL = fltL.low(rawL) * 0.78 + bodyL.band(rawL) * bodyMix
            let warmR = fltR.low(rawR) * 0.78 + bodyR.band(rawR) * bodyMix
            out.l[i] = Float(tanh(warmL * drive) * env)
            out.r[i] = Float(tanh(warmR * drive) * env)
        }
    }

    private static func renderBrass(
        freq: Double, n: Int, holdSamples: Int, attackSamples: Int, sr: Double, effort v: Double,
        glide: (Int) -> Double, rng: inout SoundSynth.SplitMix, into out: inout Stereo
    ) {
        let cents: [Double] = [-6.0, 0.0, 6.5]
        let pans: [Double] = [-0.42, 0.0, 0.42]
        var phases = cents.map { _ in rng.unit() }
        var subPhase = rng.unit()
        var fltL = SoundSynth.SVF(), fltR = SoundSynth.SVF()
        let cutScale = pow(2.0, 2.5 * (v - 0.5))
        let darkCut = min(1400.0, max(220.0, freq * 1.7)) * cutScale
        let brightCut = min(3900.0, max(680.0, freq * 5.6)) * cutScale
        let drive = 0.55 + 1.25 * v
        let lipNoise = 0.004 + 0.018 * v
        let subTilt = 1.18 - 0.36 * v

        for i in 0..<n {
            let t = Double(i) / sr
            let env = envelope(i, hold: holdSamples, total: n, attack: attackSamples)
            let bloom = pow(min(1.0, t / max(0.18, Double(attackSamples) / sr * 1.15)), 1.4)
            let vib = sin(2 * .pi * 4.4 * t) * min(1.0, max(0.0, (t - 0.45) / 0.6)) * 0.0022
            let gf = glide(i)
            let breath = rng.noise() * lipNoise * min(1.0, t / 0.06)
            var sumL = 0.0, sumR = 0.0
            for k in 0..<cents.count {
                let f = freq * pow(2.0, cents[k] / 1200.0) * (1.0 + vib) * gf
                let dt = f / sr
                phases[k] += dt
                if phases[k] >= 1.0 { phases[k] -= 1.0 }
                let saw = SoundSynth.blSaw(phases[k], dt)
                let horn =
                    saw * (0.56 + 0.14 * v) + sin(2 * .pi * phases[k]) * 0.48
                    + sin(4 * .pi * phases[k]) * (0.10 + 0.10 * v)
                let p = pans[k]
                sumL += horn * sqrt(0.5 * (1.0 - p))
                sumR += horn * sqrt(0.5 * (1.0 + p))
            }
            subPhase += (freq * 0.5 * gf) / sr
            if subPhase >= 1.0 { subPhase -= 1.0 }
            let sub = sin(2 * .pi * subPhase) * (freq < 220 ? 0.34 : 0.14) * subTilt
            let cut = min(8000, max(120, darkCut + (brightCut - darkCut) * bloom * env))
            fltL.cutoff(cut, sr: sr, q: 1.05)
            fltR.cutoff(cut, sr: sr, q: 1.05)
            let l = fltL.low(sumL / 3.0 + sub + breath)
            let r = fltR.low(sumR / 3.0 + sub - breath * 0.8)
            out.l[i] = Float(tanh(l * drive) * env)
            out.r[i] = Float(tanh(r * drive) * env)
        }
    }

    private static func renderDrone(
        freq: Double, n: Int, holdSamples: Int, attackSamples: Int, sr: Double, effort v: Double,
        glide: (Int) -> Double, rng: inout SoundSynth.SplitMix, into out: inout Stereo
    ) {
        var ph0 = rng.unit(), ph1 = rng.unit(), ph2 = rng.unit(), ph3 = rng.unit(), ph4 = rng.unit()
        var fltL = SoundSynth.SVF(), fltR = SoundSynth.SVF()
        var airL = SoundSynth.SVF(), airR = SoundSynth.SVF()
        airL.cutoff(360.0, sr: sr, q: 0.7)
        airR.cutoff(380.0, sr: sr, q: 0.7)
        let cutScale = pow(2.0, 2.3 * (v - 0.5))
        let drive = 0.6 + 1.1 * v
        let overMix = 0.18 + 0.24 * v
        let airMix = 0.010 + 0.042 * v
        let fifthTilt = 1.12 - 0.24 * v

        for i in 0..<n {
            let t = Double(i) / sr
            let env = envelope(i, hold: holdSamples, total: n, attack: attackSamples)
            let breath = 0.5 + 0.5 * sin(2 * .pi * 0.16 * t + 0.4)
            let gf = glide(i)
            ph0 += (freq * gf) / sr
            ph1 += (freq * 1.0025 * gf) / sr
            ph2 += (freq * 1.498 * gf) / sr
            ph3 += (freq * 1.502 * gf) / sr
            ph4 += (freq * 2.003 * gf) / sr
            let f0 = sin(2 * .pi * ph0)
            let f1 = sin(2 * .pi * ph1)
            let fifthL = sin(2 * .pi * ph2) * 0.34 * fifthTilt
            let fifthR = sin(2 * .pi * ph3) * 0.34 * fifthTilt
            let dt4 = (freq * 2.003 * gf) / sr
            let over = SoundSynth.blSaw(ph4 - floor(ph4), dt4) * overMix * (0.65 + 0.35 * breath)
            let cut = min(2600.0, max(110.0, freq * (1.5 + 2.7 * breath) * cutScale))
            fltL.cutoff(cut, sr: sr, q: 0.75)
            fltR.cutoff(cut * 1.04, sr: sr, q: 0.75)
            let airNoiseL = airL.low(rng.noise()) * airMix
            let airNoiseR = airR.low(rng.noise()) * airMix
            let l = fltL.low(f0 * 0.62 + f1 * 0.36 + fifthL + over) + airNoiseL
            let r = fltR.low(f0 * 0.58 + f1 * 0.40 + fifthR + over) + airNoiseR
            out.l[i] = Float(tanh(l * drive) * env)
            out.r[i] = Float(tanh(r * drive) * env)
        }
    }

    private static func renderOrgan(
        freq: Double, n: Int, holdSamples: Int, attackSamples: Int, sr: Double, effort v: Double,
        glide: (Int) -> Double, rng: inout SoundSynth.SplitMix, into out: inout Stereo
    ) {
        let partials: [(Double, Double)] = [
            (0.5, 0.32), (1.0, 1.0), (2.0, 0.52), (3.0, 0.26), (4.0, 0.16), (6.0, 0.07),
        ]
        var phasesL = partials.map { _ in rng.unit() }
        var phasesR = partials.map { _ in rng.unit() }
        var chiff = SoundSynth.SVF()
        let cutScale = pow(2.0, 2.0 * (v - 0.5))
        chiff.cutoff(min(4800.0, max(1100.0, freq * 6.0 * cutScale)), sr: sr, q: 1.8)
        let nyquist = sr * 0.44
        // Stops open with effort: upper ranks are much quieter on a soft registration.
        let stopBase = 0.06 + 0.90 * v
        let upperGains = partials.enumerated().map { index, _ in
            index <= 1 ? 1.0 : pow(stopBase, Double(index - 1))
        }
        let airMix = 0.035 + 0.16 * v
        let drive = 0.65 + 1.0 * v

        for i in 0..<n {
            let t = Double(i) / sr
            let env = envelope(i, hold: holdSamples, total: n, attack: attackSamples)
            let drift = 1.0 + 0.0012 * sin(2 * .pi * 0.45 * t)
            let gf = glide(i)
            var sumL = 0.0, sumR = 0.0
            for (k, (mult, amp)) in partials.enumerated() {
                let f = freq * mult * drift * gf
                guard f < nyquist else { continue }
                phasesL[k] += f / sr
                phasesR[k] += (f * 1.0018) / sr
                let shaped = amp * upperGains[k]
                sumL += sin(2 * .pi * phasesL[k]) * shaped
                sumR += sin(2 * .pi * phasesR[k]) * shaped
            }
            let air = chiff.band(rng.noise()) * exp(-t * 36.0) * airMix
            out.l[i] = Float(tanh((sumL * 0.48 + air) * drive) * env)
            out.r[i] = Float(tanh((sumR * 0.48 - air * 0.7) * drive) * env)
        }
    }

    private static func renderChoir(
        freq: Double, n: Int, holdSamples: Int, attackSamples: Int, sr: Double, effort v: Double,
        glide: (Int) -> Double, rng: inout SoundSynth.SplitMix, into out: inout Stereo
    ) {
        let cents: [Double] = [-9.0, -3.0, 3.5, 9.5]
        let pans: [Double] = [-0.72, -0.25, 0.25, 0.72]
        let vibRates: [Double] = [4.9, 5.25, 5.05, 5.45]
        var phases = cents.map { _ in rng.unit() }
        var vibPhases = cents.map { _ in rng.unit() * 2 * .pi }
        var f1L = SoundSynth.SVF(), f2L = SoundSynth.SVF(), f3L = SoundSynth.SVF(), bodyL = SoundSynth.SVF()
        var f1R = SoundSynth.SVF(), f2R = SoundSynth.SVF(), f3R = SoundSynth.SVF(), bodyR = SoundSynth.SVF()
        var toneL = SoundSynth.SVF(), toneR = SoundSynth.SVF()
        // Warm "oo/ah" vocal formants; effort lifts the upper vowel formants and breath.
        f1L.cutoff(390, sr: sr, q: 3.2); f1R.cutoff(405, sr: sr, q: 3.2)
        f2L.cutoff(860, sr: sr, q: 4.0); f2R.cutoff(890, sr: sr, q: 4.0)
        f3L.cutoff(2450, sr: sr, q: 5.0); f3R.cutoff(2520, sr: sr, q: 5.0)
        let toneCut = min(8000.0, max(500.0, 1900.0 * pow(2.0, 2.6 * (v - 0.5))))
        toneL.cutoff(toneCut, sr: sr, q: 0.7)
        toneR.cutoff(toneCut, sr: sr, q: 0.7)
        bodyL.cutoff(min(900, max(350, freq * 2.2)), sr: sr, q: 0.7)
        bodyR.cutoff(min(900, max(350, freq * 2.2)), sr: sr, q: 0.7)
        let f2Mix = 0.20 + 0.40 * v
        let f3Mix = 0.03 + 0.30 * v
        let breathMix = 0.008 + 0.038 * v
        let bodyMix = 0.55 - 0.15 * v
        let drive = 0.7 + 1.05 * v

        for i in 0..<n {
            let t = Double(i) / sr
            let env = envelope(i, hold: holdSamples, total: n, attack: attackSamples)
            let vibDepth = min(1.0, max(0.0, (t - 0.35) / 0.65)) * 0.0055
            let gf = glide(i)
            var sumL = 0.0, sumR = 0.0
            for k in 0..<cents.count {
                vibPhases[k] += 2 * .pi * vibRates[k] / sr
                let f = freq * pow(2.0, cents[k] / 1200.0) * (1.0 + sin(vibPhases[k]) * vibDepth) * gf
                let dt = f / sr
                phases[k] += dt
                if phases[k] >= 1.0 { phases[k] -= 1.0 }
                let s = SoundSynth.blSaw(phases[k], dt) * 0.55 + sin(2 * .pi * phases[k]) * 0.45
                let p = pans[k]
                sumL += s * sqrt(0.5 * (1.0 - p))
                sumR += s * sqrt(0.5 * (1.0 + p))
            }
            let breath = rng.noise() * breathMix
            let inL = toneL.low(sumL / 4.0) + breath
            let inR = toneR.low(sumR / 4.0) - breath * 0.8
            let vL =
                f1L.band(inL) * 0.78 + f2L.band(inL) * f2Mix + f3L.band(inL) * f3Mix
                + bodyL.low(inL) * bodyMix
            let vR =
                f1R.band(inR) * 0.78 + f2R.band(inR) * f2Mix + f3R.band(inR) * f3Mix
                + bodyR.low(inR) * bodyMix
            out.l[i] = Float(tanh(vL * drive) * env)
            out.r[i] = Float(tanh(vR * drive) * env)
        }
    }

    private static func renderFelt(
        freq: Double, midi: Double, n: Int, holdSamples: Int, attackSamples: Int, sr: Double,
        effort v: Double, glide: (Int) -> Double, rng: inout SoundSynth.SplitMix, into out: inout Stereo
    ) {
        // Felt-hammer upright piano: soft muffled strike, warm stretched harmonics, long singing fundamental.
        let partials: [(Double, Double, Double)] = [
            (1.0, 1.00, 0.55),
            (2.0, 0.36, 1.35),
            (3.0, 0.14, 2.60),
            (4.0, 0.055, 4.40),
            (5.0, 0.022, 6.80),
        ]
        let inharmonicity = 0.00018 * pow(2.0, (midi - 60.0) / 18.0)
        let decayScale = pow(2.0, (midi - 60.0) / 36.0)
        let keyPan = max(-0.45, min(0.45, (midi - 60.0) / 56.0))
        let gainL = sqrt(0.5 * (1.0 - keyPan))
        let gainR = sqrt(0.5 * (1.0 + keyPan))
        var hammer = SoundSynth.SVF()
        // Soft touch damps the hammer felt and upper partials; a hard note opens both.
        hammer.cutoff(110.0 + 700.0 * v, sr: sr, q: 0.9)
        let nyquist = sr * 0.44
        let detuneB = 1.0009
        let partialBase = 0.08 + 0.96 * v
        let partialGains = partials.enumerated().map { index, _ in
            index == 0 ? 1.0 : pow(partialBase, Double(index))
        }
        let thumpGain = 0.045 + 0.30 * v
        let drive = 0.75 + 0.8 * v
        var phaseA = partials.map { _ in 0.0 }
        var phaseB = partials.enumerated().map { index, _ in Double(index) * 0.4 / (2 * .pi) }

        for i in 0..<n {
            let t = Double(i) / sr
            let atk = i < attackSamples ? Double(i) / Double(max(1, attackSamples)) : 1.0
            let rel: Double
            if i <= holdSamples {
                rel = 1.0
            } else {
                let rem = max(1, n - holdSamples)
                let x = min(1.0, Double(i - holdSamples) / Double(rem))
                rel = pow(1.0 - x, 2.2)
            }
            let gf = glide(i)
            var sumL = 0.0, sumR = 0.0
            for (k, (mult, amp, decay)) in partials.enumerated() {
                let stretch = sqrt(1.0 + inharmonicity * mult * mult)
                let f = freq * mult * stretch * gf
                guard f < nyquist else { continue }
                let d = exp(-t * decay * decayScale)
                phaseA[k] += f / sr
                phaseB[k] += (f * detuneB) / sr
                let a = sin(2 * .pi * phaseA[k])
                let b = sin(2 * .pi * phaseB[k])
                let shaped = amp * partialGains[k]
                sumL += (a * 0.65 + b * 0.35) * shaped * d
                sumR += (a * 0.35 + b * 0.65) * shaped * d
            }
            let feltThump = hammer.low(rng.noise()) * exp(-t * (70.0 + 45.0 * (1.0 - v))) * thumpGain
            let env = atk * rel
            out.l[i] = Float(tanh((sumL * gainL + feltThump) * drive) * env)
            out.r[i] = Float(tanh((sumR * gainR + feltThump) * drive) * env)
        }
    }

    /// A small deterministic stereo early-reflection halo shared by the sustained voices.
    private static func addEarlyReflections(_ out: inout Stereo) {
        let n = out.count
        guard n > 480 else { return }
        let dryL = out.l, dryR = out.r
        let taps: [(ms: Double, gain: Double, cross: Double)] = [
            (6.5, 0.14, 0.55), (11.5, 0.10, -0.45), (19.0, 0.07, 0.35), (31.0, 0.045, -0.25),
        ]
        for tap in taps {
            let delay = Int(tap.ms * 0.001 * Stereo.rate)
            guard delay < n else { continue }
            for i in delay..<n {
                let a = Double(dryL[i - delay])
                let b = Double(dryR[i - delay])
                out.l[i] += Float((a + b * tap.cross * 0.5) * tap.gain)
                out.r[i] += Float((b + a * tap.cross * 0.5) * tap.gain)
            }
        }
    }

    /// Optional small-speaker translation: centre sub bass and weave a quiet harmonic lane
    /// around 160–350 Hz from the rectified low signal so low cues survive tiny drivers.
    private static func applySmallSpeaker(_ out: inout Stereo) {
        let n = out.count
        guard n > 0 else { return }
        let sr = Stereo.rate
        var lowL = SoundSynth.SVF(), lowR = SoundSynth.SVF()
        var band = SoundSynth.SVF(), lowpass = SoundSynth.SVF(), highpass = SoundSynth.SVF()
        lowL.cutoff(95, sr: sr, q: 0.7)
        lowR.cutoff(95, sr: sr, q: 0.7)
        band.cutoff(240, sr: sr, q: 1.0)
        lowpass.cutoff(360, sr: sr, q: 0.7)
        highpass.cutoff(150, sr: sr, q: 0.7)
        for i in 0..<n {
            let l = Double(out.l[i]), r = Double(out.r[i])
            let mono = 0.5 * (l + r)
            let ll = lowL.low(l), lr = lowR.low(r)
            let lowMono = 0.5 * (ll + lr)
            let rectified = abs(mono)
            let lane = highpass.high(lowpass.low(band.band(rectified))) * 0.85
            out.l[i] = Float((l - ll + lowMono) + lane)
            out.r[i] = Float((r - lr + lowMono) + lane)
        }
    }
}
