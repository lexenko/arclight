import Foundation

extension SoundPhrase.SynthNote {
    /// Coefficients are constant for the whole note. Keep each oscillator's
    /// tuning and stereo placement together, outside the sample loop.
    private struct Oscillator {
        let detune: Double
        let left: Double
        let right: Double
        let vibratoStep: Double

        init(_ cents: Double, pan: Double, vibrato: Double = 0) {
            detune = pow(2.0, cents / 1200.0)
            left = sqrt(0.5 * (1.0 - pan))
            right = sqrt(0.5 * (1.0 + pan))
            vibratoStep = 2 * .pi * vibrato / Stereo.rate
        }
    }

    func renderStrings(rng: inout SoundSynth.SplitMix, into out: inout Stereo) {
        let players = [
            Oscillator(-11.5, pan: -0.68, vibrato: 4.7),
            Oscillator(-4.5, pan: -0.32, vibrato: 5.1),
            Oscillator(0.0, pan: 0.0, vibrato: 5.35),
            Oscillator(5.0, pan: 0.34, vibrato: 4.95),
            Oscillator(12.0, pan: 0.68, vibrato: 5.5),
        ]
        var phases = players.map { _ in rng.unit() }
        var vibPhases = players.map { _ in rng.unit() * 2 * .pi }
        var subPhase = rng.unit()
        var fltL = SoundSynth.SVF(), fltR = SoundSynth.SVF()
        var bodyL = SoundSynth.SVF(), bodyR = SoundSynth.SVF()
        // Effort opens the bow: softer notes are darker and more intimate, louder notes bloom.
        let cutScale = pow(2.0, 2.7 * (effort - 0.5))
        let baseCut = min(3600.0, max(480.0, frequency * 3.2)) * cutScale
        let openCut = min(5200.0, max(900.0, frequency * 5.8)) * cutScale
        bodyL.cutoff(min(900.0, max(240.0, frequency * 1.6)), sr: sr, q: 0.7)
        bodyR.cutoff(min(900.0, max(240.0, frequency * 1.6)), sr: sr, q: 0.7)
        let drive = 0.55 + 1.25 * effort
        let bowNoise = 0.008 + 0.036 * effort
        let bodyMix = 0.34 - 0.12 * effort
        let subTilt = 1.25 - 0.45 * effort

        for i in 0..<sampleCount {
            let t = Double(i) / sr
            let env = envelope(i)
            let vibDepth = min(1.0, max(0.0, (t - 0.28) / 0.55)) * 0.0052
            let gf = glide(i)
            let bowAir = rng.noise() * bowNoise * min(1.0, t / 0.08)
            var sumL = 0.0, sumR = 0.0
            for k in players.indices {
                vibPhases[k] += players[k].vibratoStep
                let detune = players[k].detune * (1.0 + sin(vibPhases[k]) * vibDepth)
                let f = frequency * detune * gf
                let dt = f / sr
                phases[k] += dt
                if phases[k] >= 1.0 { phases[k] -= 1.0 }
                let s = SoundSynth.blSaw(phases[k], dt) * 0.72 + sin(2 * .pi * phases[k]) * 0.28
                sumL += s * players[k].left
                sumR += s * players[k].right
            }
            // Subtle warm cello octave foundation on mid/low registers.
            subPhase += (frequency * 0.5 * gf) / sr
            if subPhase >= 1.0 { subPhase -= 1.0 }
            let subWeight = (frequency < 440 ? 0.22 : 0.08) * subTilt
            let sub = sin(2 * .pi * subPhase) * subWeight
            let cut = min(9000, max(180, baseCut + (openCut - baseCut) * pow(env, 1.3)))
            fltL.cutoff(cut, sr: sr, q: 0.78)
            fltR.cutoff(cut, sr: sr, q: 0.78)
            let rawL = (sumL / Double(players.count)) + sub + bowAir
            let rawR = (sumR / Double(players.count)) + sub - bowAir * 0.8
            let warmL = fltL.low(rawL) * 0.78 + bodyL.band(rawL) * bodyMix
            let warmR = fltR.low(rawR) * 0.78 + bodyR.band(rawR) * bodyMix
            out.l[i] = Float(tanh(warmL * drive) * env)
            out.r[i] = Float(tanh(warmR * drive) * env)
        }
    }

    func renderBrass(rng: inout SoundSynth.SplitMix, into out: inout Stereo) {
        let players = [
            Oscillator(-6.0, pan: -0.42),
            Oscillator(0.0, pan: 0.0),
            Oscillator(6.5, pan: 0.42),
        ]
        var phases = players.map { _ in rng.unit() }
        var subPhase = rng.unit()
        var fltL = SoundSynth.SVF(), fltR = SoundSynth.SVF()
        let cutScale = pow(2.0, 2.5 * (effort - 0.5))
        let darkCut = min(1400.0, max(220.0, frequency * 1.7)) * cutScale
        let brightCut = min(3900.0, max(680.0, frequency * 5.6)) * cutScale
        let drive = 0.55 + 1.25 * effort
        let lipNoise = 0.004 + 0.018 * effort
        let subTilt = 1.18 - 0.36 * effort

        for i in 0..<sampleCount {
            let t = Double(i) / sr
            let env = envelope(i)
            let bloom = pow(min(1.0, t / max(0.18, Double(attackSamples) / sr * 1.15)), 1.4)
            let vib = sin(2 * .pi * 4.4 * t) * min(1.0, max(0.0, (t - 0.45) / 0.6)) * 0.0022
            let gf = glide(i)
            let breath = rng.noise() * lipNoise * min(1.0, t / 0.06)
            var sumL = 0.0, sumR = 0.0
            for k in players.indices {
                let f = frequency * players[k].detune * (1.0 + vib) * gf
                let dt = f / sr
                phases[k] += dt
                if phases[k] >= 1.0 { phases[k] -= 1.0 }
                let saw = SoundSynth.blSaw(phases[k], dt)
                let horn =
                    saw * (0.56 + 0.14 * effort) + sin(2 * .pi * phases[k]) * 0.48
                    + sin(4 * .pi * phases[k]) * (0.10 + 0.10 * effort)
                sumL += horn * players[k].left
                sumR += horn * players[k].right
            }
            subPhase += (frequency * 0.5 * gf) / sr
            if subPhase >= 1.0 { subPhase -= 1.0 }
            let sub = sin(2 * .pi * subPhase) * (frequency < 220 ? 0.34 : 0.14) * subTilt
            let cut = min(8000, max(120, darkCut + (brightCut - darkCut) * bloom * env))
            fltL.cutoff(cut, sr: sr, q: 1.05)
            fltR.cutoff(cut, sr: sr, q: 1.05)
            let l = fltL.low(sumL / Double(players.count) + sub + breath)
            let r = fltR.low(sumR / Double(players.count) + sub - breath * 0.8)
            out.l[i] = Float(tanh(l * drive) * env)
            out.r[i] = Float(tanh(r * drive) * env)
        }
    }

    func renderChoir(rng: inout SoundSynth.SplitMix, into out: inout Stereo) {
        let players = [
            Oscillator(-9.0, pan: -0.72, vibrato: 4.9),
            Oscillator(-3.0, pan: -0.25, vibrato: 5.25),
            Oscillator(3.5, pan: 0.25, vibrato: 5.05),
            Oscillator(9.5, pan: 0.72, vibrato: 5.45),
        ]
        var phases = players.map { _ in rng.unit() }
        var vibPhases = players.map { _ in rng.unit() * 2 * .pi }
        var f1L = SoundSynth.SVF(), f2L = SoundSynth.SVF(), f3L = SoundSynth.SVF(), bodyL = SoundSynth.SVF()
        var f1R = SoundSynth.SVF(), f2R = SoundSynth.SVF(), f3R = SoundSynth.SVF(), bodyR = SoundSynth.SVF()
        var toneL = SoundSynth.SVF(), toneR = SoundSynth.SVF()
        // Warm "oo/ah" vocal formants; effort lifts the upper vowel formants and breath.
        f1L.cutoff(390, sr: sr, q: 3.2); f1R.cutoff(405, sr: sr, q: 3.2)
        f2L.cutoff(860, sr: sr, q: 4.0); f2R.cutoff(890, sr: sr, q: 4.0)
        f3L.cutoff(2450, sr: sr, q: 5.0); f3R.cutoff(2520, sr: sr, q: 5.0)
        let toneCut = min(8000.0, max(500.0, 1900.0 * pow(2.0, 2.6 * (effort - 0.5))))
        toneL.cutoff(toneCut, sr: sr, q: 0.7)
        toneR.cutoff(toneCut, sr: sr, q: 0.7)
        bodyL.cutoff(min(900, max(350, frequency * 2.2)), sr: sr, q: 0.7)
        bodyR.cutoff(min(900, max(350, frequency * 2.2)), sr: sr, q: 0.7)
        let f2Mix = 0.20 + 0.40 * effort
        let f3Mix = 0.03 + 0.30 * effort
        let breathMix = 0.008 + 0.038 * effort
        let bodyMix = 0.55 - 0.15 * effort
        let drive = 0.7 + 1.05 * effort

        for i in 0..<sampleCount {
            let t = Double(i) / sr
            let env = envelope(i)
            let vibDepth = min(1.0, max(0.0, (t - 0.35) / 0.65)) * 0.0055
            let gf = glide(i)
            var sumL = 0.0, sumR = 0.0
            for k in players.indices {
                vibPhases[k] += players[k].vibratoStep
                let f = frequency * players[k].detune * (1.0 + sin(vibPhases[k]) * vibDepth) * gf
                let dt = f / sr
                phases[k] += dt
                if phases[k] >= 1.0 { phases[k] -= 1.0 }
                let s = SoundSynth.blSaw(phases[k], dt) * 0.55 + sin(2 * .pi * phases[k]) * 0.45
                sumL += s * players[k].left
                sumR += s * players[k].right
            }
            let breath = rng.noise() * breathMix
            let inL = toneL.low(sumL / Double(players.count)) + breath
            let inR = toneR.low(sumR / Double(players.count)) - breath * 0.8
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
}
