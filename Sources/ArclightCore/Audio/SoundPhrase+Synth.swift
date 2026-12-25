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

    static func renderSynthNote(
        _ voice: SynthVoice, midi: Double, gateSeconds: Double, attackSeconds: Double?, seed: UInt64
    ) -> Stereo {
        let sr = Stereo.rate
        let freq = 440.0 * pow(2.0, (midi - 69.0) / 12.0)
        let hold = max(0.05, gateSeconds > 0 ? gateSeconds : voice.defaultDuration)
        let release = voice.releaseDuration
        let total = hold + release
        let n = max(2, Int((total * sr).rounded()))
        let holdSamples = Int((hold * sr).rounded())
        let attack = max(0.004, min(hold * 0.92, attackSeconds ?? voice.defaultAttack))
        let attackSamples = max(1, Int((attack * sr).rounded()))
        var out = Stereo(count: n)
        var rng = SoundSynth.SplitMix(seed: seed &+ UInt64((midi * 100).rounded()) &* 2654435761)

        switch voice {
        case .strings:
            renderStrings(
                freq: freq, n: n, holdSamples: holdSamples, attackSamples: attackSamples, sr: sr, rng: &rng, into: &out)
        case .brass:
            renderBrass(
                freq: freq, n: n, holdSamples: holdSamples, attackSamples: attackSamples, sr: sr, rng: &rng, into: &out)
        case .drone:
            renderDrone(
                freq: freq, n: n, holdSamples: holdSamples, attackSamples: attackSamples, sr: sr, rng: &rng, into: &out)
        case .organ:
            renderOrgan(
                freq: freq, n: n, holdSamples: holdSamples, attackSamples: attackSamples, sr: sr, rng: &rng, into: &out)
        case .choir:
            renderChoir(
                freq: freq, n: n, holdSamples: holdSamples, attackSamples: attackSamples, sr: sr, rng: &rng, into: &out)
        case .felt:
            renderFelt(
                freq: freq, midi: midi, n: n, holdSamples: holdSamples, attackSamples: attackSamples, sr: sr,
                rng: &rng, into: &out)
        }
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
        freq: Double, n: Int, holdSamples: Int, attackSamples: Int, sr: Double, rng: inout SoundSynth.SplitMix,
        into out: inout Stereo
    ) {
        let cents: [Double] = [-11.5, -4.5, 0.0, 5.0, 12.0]
        let pans: [Double] = [-0.68, -0.32, 0.0, 0.34, 0.68]
        let vibRates: [Double] = [4.7, 5.1, 5.35, 4.95, 5.5]
        var phases = cents.map { _ in rng.unit() }
        var vibPhases = cents.map { _ in rng.unit() * 2 * .pi }
        var subPhase = rng.unit()
        var fltL = SoundSynth.SVF(), fltR = SoundSynth.SVF()
        var bodyL = SoundSynth.SVF(), bodyR = SoundSynth.SVF()
        let baseCut = min(3200.0, max(580.0, freq * 3.6))
        let openCut = min(4600.0, max(1100.0, freq * 6.2))
        bodyL.cutoff(min(900.0, max(240.0, freq * 1.6)), sr: sr, q: 0.7)
        bodyR.cutoff(min(900.0, max(240.0, freq * 1.6)), sr: sr, q: 0.7)

        for i in 0..<n {
            let t = Double(i) / sr
            let env = envelope(i, hold: holdSamples, total: n, attack: attackSamples)
            let vibDepth = min(1.0, max(0.0, (t - 0.28) / 0.55)) * 0.0052
            let bowAir = rng.noise() * 0.018 * min(1.0, t / 0.08)
            var sumL = 0.0, sumR = 0.0
            for v in 0..<cents.count {
                vibPhases[v] += 2 * .pi * vibRates[v] / sr
                let detune = pow(2.0, cents[v] / 1200.0) * (1.0 + sin(vibPhases[v]) * vibDepth)
                let f = freq * detune
                let dt = f / sr
                phases[v] += dt
                if phases[v] >= 1.0 { phases[v] -= 1.0 }
                let s = SoundSynth.blSaw(phases[v], dt) * 0.72 + sin(2 * .pi * phases[v]) * 0.28
                let p = pans[v]
                sumL += s * sqrt(0.5 * (1.0 - p))
                sumR += s * sqrt(0.5 * (1.0 + p))
            }
            // Subtle warm cello octave foundation on mid/low registers.
            subPhase += (freq * 0.5) / sr
            if subPhase >= 1.0 { subPhase -= 1.0 }
            let subWeight = freq < 440 ? 0.22 : 0.08
            let sub = sin(2 * .pi * subPhase) * subWeight
            let cut = baseCut + (openCut - baseCut) * pow(env, 1.3)
            fltL.cutoff(cut, sr: sr, q: 0.78)
            fltR.cutoff(cut, sr: sr, q: 0.78)
            let rawL = (sumL / Double(cents.count)) + sub + bowAir
            let rawR = (sumR / Double(cents.count)) + sub - bowAir * 0.8
            let warmL = fltL.low(rawL) * 0.78 + bodyL.band(rawL) * 0.26
            let warmR = fltR.low(rawR) * 0.78 + bodyR.band(rawR) * 0.26
            out.l[i] = Float(tanh(warmL * 1.15) * env)
            out.r[i] = Float(tanh(warmR * 1.15) * env)
        }
    }

    private static func renderBrass(
        freq: Double, n: Int, holdSamples: Int, attackSamples: Int, sr: Double, rng: inout SoundSynth.SplitMix,
        into out: inout Stereo
    ) {
        let cents: [Double] = [-6.0, 0.0, 6.5]
        let pans: [Double] = [-0.42, 0.0, 0.42]
        var phases = cents.map { _ in rng.unit() }
        var subPhase = rng.unit()
        var fltL = SoundSynth.SVF(), fltR = SoundSynth.SVF()
        let darkCut = min(1400.0, max(220.0, freq * 1.7))
        let brightCut = min(3600.0, max(680.0, freq * 5.6))

        for i in 0..<n {
            let t = Double(i) / sr
            let env = envelope(i, hold: holdSamples, total: n, attack: attackSamples)
            let bloom = pow(min(1.0, t / max(0.18, Double(attackSamples) / sr * 1.15)), 1.4)
            let vib = sin(2 * .pi * 4.4 * t) * min(1.0, max(0.0, (t - 0.45) / 0.6)) * 0.0022
            var sumL = 0.0, sumR = 0.0
            for v in 0..<cents.count {
                let f = freq * pow(2.0, cents[v] / 1200.0) * (1.0 + vib)
                let dt = f / sr
                phases[v] += dt
                if phases[v] >= 1.0 { phases[v] -= 1.0 }
                let saw = SoundSynth.blSaw(phases[v], dt)
                let horn = saw * 0.62 + sin(2 * .pi * phases[v]) * 0.48 + sin(4 * .pi * phases[v]) * 0.16
                let p = pans[v]
                sumL += horn * sqrt(0.5 * (1.0 - p))
                sumR += horn * sqrt(0.5 * (1.0 + p))
            }
            subPhase += (freq * 0.5) / sr
            if subPhase >= 1.0 { subPhase -= 1.0 }
            let sub = sin(2 * .pi * subPhase) * (freq < 220 ? 0.34 : 0.14)
            let cut = darkCut + (brightCut - darkCut) * bloom * env
            fltL.cutoff(cut, sr: sr, q: 1.05)
            fltR.cutoff(cut, sr: sr, q: 1.05)
            let l = fltL.low(sumL / 3.0 + sub)
            let r = fltR.low(sumR / 3.0 + sub)
            out.l[i] = Float(tanh(l * 1.45) * env)
            out.r[i] = Float(tanh(r * 1.45) * env)
        }
    }

    private static func renderDrone(
        freq: Double, n: Int, holdSamples: Int, attackSamples: Int, sr: Double, rng: inout SoundSynth.SplitMix,
        into out: inout Stereo
    ) {
        var ph0 = rng.unit(), ph1 = rng.unit(), ph2 = rng.unit(), ph3 = rng.unit(), ph4 = rng.unit()
        var fltL = SoundSynth.SVF(), fltR = SoundSynth.SVF()
        var airL = SoundSynth.SVF(), airR = SoundSynth.SVF()
        airL.cutoff(360.0, sr: sr, q: 0.7)
        airR.cutoff(380.0, sr: sr, q: 0.7)

        for i in 0..<n {
            let t = Double(i) / sr
            let env = envelope(i, hold: holdSamples, total: n, attack: attackSamples)
            let breath = 0.5 + 0.5 * sin(2 * .pi * 0.16 * t + 0.4)
            ph0 += freq / sr
            ph1 += (freq * 1.0025) / sr
            ph2 += (freq * 1.498) / sr
            ph3 += (freq * 1.502) / sr
            ph4 += (freq * 2.003) / sr
            let f0 = sin(2 * .pi * ph0)
            let f1 = sin(2 * .pi * ph1)
            let fifthL = sin(2 * .pi * ph2) * 0.34
            let fifthR = sin(2 * .pi * ph3) * 0.34
            let dt4 = (freq * 2.003) / sr
            let over = SoundSynth.blSaw(ph4 - floor(ph4), dt4) * (0.14 + 0.14 * breath)
            let cut = min(1600.0, max(160.0, freq * (2.2 + 2.6 * breath)))
            fltL.cutoff(cut, sr: sr, q: 0.75)
            fltR.cutoff(cut * 1.04, sr: sr, q: 0.75)
            let airNoiseL = airL.low(rng.noise()) * 0.045
            let airNoiseR = airR.low(rng.noise()) * 0.045
            let l = fltL.low(f0 * 0.62 + f1 * 0.36 + fifthL + over) + airNoiseL
            let r = fltR.low(f0 * 0.58 + f1 * 0.40 + fifthR + over) + airNoiseR
            out.l[i] = Float(tanh(l * 1.2) * env)
            out.r[i] = Float(tanh(r * 1.2) * env)
        }
    }

    private static func renderOrgan(
        freq: Double, n: Int, holdSamples: Int, attackSamples: Int, sr: Double, rng: inout SoundSynth.SplitMix,
        into out: inout Stereo
    ) {
        let partials: [(Double, Double)] = [
            (0.5, 0.32), (1.0, 1.0), (2.0, 0.52), (3.0, 0.26), (4.0, 0.16), (6.0, 0.07),
        ]
        var phasesL = partials.map { _ in rng.unit() }
        var phasesR = partials.map { _ in rng.unit() }
        var chiff = SoundSynth.SVF()
        chiff.cutoff(min(4200.0, max(1200.0, freq * 6.0)), sr: sr, q: 1.8)
        let nyquist = sr * 0.44

        for i in 0..<n {
            let t = Double(i) / sr
            let env = envelope(i, hold: holdSamples, total: n, attack: attackSamples)
            let drift = 1.0 + 0.0012 * sin(2 * .pi * 0.45 * t)
            var sumL = 0.0, sumR = 0.0
            for (k, (mult, amp)) in partials.enumerated() {
                let f = freq * mult * drift
                guard f < nyquist else { continue }
                phasesL[k] += f / sr
                phasesR[k] += (f * 1.0018) / sr
                sumL += sin(2 * .pi * phasesL[k]) * amp
                sumR += sin(2 * .pi * phasesR[k]) * amp
            }
            let air = chiff.band(rng.noise()) * exp(-t * 36.0) * 0.14
            out.l[i] = Float(tanh((sumL * 0.48 + air) * 1.15) * env)
            out.r[i] = Float(tanh((sumR * 0.48 - air * 0.7) * 1.15) * env)
        }
    }

    private static func renderChoir(
        freq: Double, n: Int, holdSamples: Int, attackSamples: Int, sr: Double, rng: inout SoundSynth.SplitMix,
        into out: inout Stereo
    ) {
        let cents: [Double] = [-9.0, -3.0, 3.5, 9.5]
        let pans: [Double] = [-0.72, -0.25, 0.25, 0.72]
        let vibRates: [Double] = [4.9, 5.25, 5.05, 5.45]
        var phases = cents.map { _ in rng.unit() }
        var vibPhases = cents.map { _ in rng.unit() * 2 * .pi }
        var f1L = SoundSynth.SVF(), f2L = SoundSynth.SVF(), f3L = SoundSynth.SVF(), bodyL = SoundSynth.SVF()
        var f1R = SoundSynth.SVF(), f2R = SoundSynth.SVF(), f3R = SoundSynth.SVF(), bodyR = SoundSynth.SVF()
        // Warm "oo/ah" vocal formants.
        f1L.cutoff(390, sr: sr, q: 3.2); f1R.cutoff(405, sr: sr, q: 3.2)
        f2L.cutoff(860, sr: sr, q: 4.0); f2R.cutoff(890, sr: sr, q: 4.0)
        f3L.cutoff(2450, sr: sr, q: 5.0); f3R.cutoff(2520, sr: sr, q: 5.0)
        bodyL.cutoff(min(900, max(350, freq * 2.2)), sr: sr, q: 0.7)
        bodyR.cutoff(min(900, max(350, freq * 2.2)), sr: sr, q: 0.7)

        for i in 0..<n {
            let t = Double(i) / sr
            let env = envelope(i, hold: holdSamples, total: n, attack: attackSamples)
            let vibDepth = min(1.0, max(0.0, (t - 0.35) / 0.65)) * 0.0055
            var sumL = 0.0, sumR = 0.0
            for v in 0..<cents.count {
                vibPhases[v] += 2 * .pi * vibRates[v] / sr
                let f = freq * pow(2.0, cents[v] / 1200.0) * (1.0 + sin(vibPhases[v]) * vibDepth)
                let dt = f / sr
                phases[v] += dt
                if phases[v] >= 1.0 { phases[v] -= 1.0 }
                let s = SoundSynth.blSaw(phases[v], dt) * 0.55 + sin(2 * .pi * phases[v]) * 0.45
                let p = pans[v]
                sumL += s * sqrt(0.5 * (1.0 - p))
                sumR += s * sqrt(0.5 * (1.0 + p))
            }
            let breath = rng.noise() * 0.025
            let inL = sumL / 4.0 + breath
            let inR = sumR / 4.0 - breath * 0.8
            let vL = f1L.band(inL) * 0.75 + f2L.band(inL) * 0.42 + f3L.band(inL) * 0.14 + bodyL.low(inL) * 0.45
            let vR = f1R.band(inR) * 0.75 + f2R.band(inR) * 0.42 + f3R.band(inR) * 0.14 + bodyR.low(inR) * 0.45
            out.l[i] = Float(tanh(vL * 1.3) * env)
            out.r[i] = Float(tanh(vR * 1.3) * env)
        }
    }

    private static func renderFelt(
        freq: Double, midi: Double, n: Int, holdSamples: Int, attackSamples: Int, sr: Double,
        rng: inout SoundSynth.SplitMix, into out: inout Stereo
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
        hammer.cutoff(320.0, sr: sr, q: 0.9)
        let nyquist = sr * 0.44
        let detuneB = 1.0009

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
            var sumL = 0.0, sumR = 0.0
            for (k, (mult, amp, decay)) in partials.enumerated() {
                let stretch = sqrt(1.0 + inharmonicity * mult * mult)
                let f = freq * mult * stretch
                guard f < nyquist else { continue }
                let d = exp(-t * decay * decayScale)
                let a = sin(2 * .pi * f * t)
                let b = sin(2 * .pi * f * detuneB * t + Double(k) * 0.4)
                sumL += (a * 0.65 + b * 0.35) * amp * d
                sumR += (a * 0.35 + b * 0.65) * amp * d
            }
            let feltThump = hammer.low(rng.noise()) * exp(-t * 95.0) * 0.16
            let env = atk * rel
            out.l[i] = Float(tanh((sumL * gainL + feltThump) * 1.1) * env)
            out.r[i] = Float(tanh((sumR * gainR + feltThump) * 1.1) * env)
        }
    }
}
