import Foundation

extension SoundPhrase.SynthNote {
    func renderOrgan(rng: inout SoundSynth.SplitMix, into out: inout Stereo) {
        let partials: [(Double, Double)] = [
            (0.5, 0.32), (1.0, 1.0), (2.0, 0.52), (3.0, 0.26), (4.0, 0.16), (6.0, 0.07),
        ]
        var phasesL = partials.map { _ in rng.unit() }
        var phasesR = partials.map { _ in rng.unit() }
        var chiff = SoundSynth.SVF()
        let cutScale = pow(2.0, 2.0 * (effort - 0.5))
        chiff.cutoff(min(4800.0, max(1100.0, frequency * 6.0 * cutScale)), sr: sr, q: 1.8)
        let nyquist = sr * 0.44
        // Stops open with effort: upper ranks are much quieter on a soft registration.
        let stopBase = 0.06 + 0.90 * effort
        let upperGains = partials.enumerated().map { index, _ in
            index <= 1 ? 1.0 : pow(stopBase, Double(index - 1))
        }
        let airMix = 0.035 + 0.16 * effort
        let drive = 0.65 + 1.0 * effort

        for i in 0..<sampleCount {
            let t = Double(i) / sr
            let env = envelope(i)
            let drift = 1.0 + 0.0012 * sin(2 * .pi * 0.45 * t)
            let gf = glide(i)
            var sumL = 0.0, sumR = 0.0
            for (k, (mult, amp)) in partials.enumerated() {
                let f = frequency * mult * drift * gf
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

    func renderFelt(rng: inout SoundSynth.SplitMix, into out: inout Stereo) {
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
        hammer.cutoff(110.0 + 700.0 * effort, sr: sr, q: 0.9)
        let nyquist = sr * 0.44
        let detuneB = 1.0009
        let partialBase = 0.08 + 0.96 * effort
        let partialGains = partials.enumerated().map { index, _ in
            index == 0 ? 1.0 : pow(partialBase, Double(index))
        }
        let thumpGain = 0.045 + 0.30 * effort
        let drive = 0.75 + 0.8 * effort
        var phaseA = partials.map { _ in 0.0 }
        var phaseB = partials.enumerated().map { index, _ in Double(index) * 0.4 / (2 * .pi) }

        for i in 0..<sampleCount {
            let t = Double(i) / sr
            let atk = i < attackSamples ? Double(i) / Double(max(1, attackSamples)) : 1.0
            let rel = release(i, exponent: 2.2)
            let gf = glide(i)
            var sumL = 0.0, sumR = 0.0
            for (k, (mult, amp, decay)) in partials.enumerated() {
                let stretch = sqrt(1.0 + inharmonicity * mult * mult)
                let f = frequency * mult * stretch * gf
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
            let feltThump = hammer.low(rng.noise()) * exp(-t * (70.0 + 45.0 * (1.0 - effort))) * thumpGain
            let env = atk * rel
            out.l[i] = Float(tanh((sumL * gainL + feltThump) * drive) * env)
            out.r[i] = Float(tanh((sumR * gainR + feltThump) * drive) * env)
        }
    }
}
