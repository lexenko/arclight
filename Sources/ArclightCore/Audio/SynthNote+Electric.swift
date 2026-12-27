import Foundation

extension SoundPhrase.SynthNote {
    /// Pluck a stretched string and sense its motion at a magnetic pickup.
    /// Pick position and pickup position suppress different harmonics.
    func renderGuitar(rng: inout SoundSynth.SplitMix, into out: inout Stereo) {
        let pick = 0.23 + 0.028 * rng.noise()
        let pickup = 0.16 + 0.01 * rng.noise()
        let stiffness = 0.000035 * pow(2, (midi - 52) / 18)
        let damping = 0.04 + 0.46 * (1 - effort) * (1 - effort)
        let decay = 0.33 * pow(2, (midi - 55) / 38)
        let step = 2 * Double.pi * frequency / sr
        let modes = (1...18).map { index -> (ratio: Double, level: Double, loss: Double) in
            let h = Double(index)
            let shape = sin(.pi * h * pick) * sin(.pi * h * pickup) / pow(h, 1.3)
            let ratio = h * sqrt((1 + stiffness * h * h) / (1 + stiffness))
            let loss = exp(-(decay + h * h * (0.04 - 0.022 * effort)) / sr)
            return (ratio, shape * exp(-damping * (h - 1)), loss)
        }
        var levels = modes.map(\.level)
        var edge = SoundSynth.SVF()
        edge.cutoff(1900 + 1600 * effort, sr: sr, q: 0.78)
        var coupling = SoundSynth.SVF()
        coupling.cutoff(24, sr: sr, q: 0.707)
        var phase = 0.0
        for i in 0..<sampleCount {
            let t = Double(i) / sr
            // The extra tension of a harder pick relaxes during the attack.
            phase += step * glide(i) * (1 + 0.005 * effort * exp(-33 * t))
            var string = 0.0
            for k in modes.indices {
                string += levels[k] * sin(phase * modes[k].ratio)
                levels[k] *= modes[k].loss
            }
            let transient = edge.band(rng.noise()) * (0.03 + effort * 0.09) * exp(-95 * t)
            let sample = Float(envelope(i) * coupling.high(tanh((string + transient) * (0.82 + effort * 0.68))))
            out.l[i] = sample
            out.r[i] = sample
        }
    }

    /// A centered saw bass with a fast filter envelope, or a pulse lead with
    /// slow width modulation and vibrato that arrives after the attack.
    func renderOscillator(bass: Bool, rng: inout SoundSynth.SplitMix, into out: inout Stereo) {
        var phase = rng.unit()
        let offset = rng.unit() * 2 * Double.pi
        let drive = 0.92 + 0.74 * effort
        var filter = SoundSynth.SVF()
        // Saturating an asymmetric pulse introduces a slowly varying DC offset.
        // Remove it before the envelope so the tail still reaches zero.
        var coupling = SoundSynth.SVF()
        coupling.cutoff(bass ? 12 : 24, sr: sr, q: 0.707)
        for i in 0..<sampleCount {
            let t = Double(i) / sr
            let vibrato = bass ? 0 : min(1, max(0, (t - 0.12) * 4)) * 0.0035 * sin(2 * .pi * 5.1 * t + offset)
            let hz = frequency * glide(i) * (1 + vibrato)
            let step = hz / sr
            phase += step
            if phase >= 1 { phase -= 1 }
            let ramp = Self.saw(phase, step: step)
            let wave: Double
            let cutoff: Double
            if bass {
                wave = 0.58 * sin(2 * .pi * phase) - 0.52 * ramp
                cutoff = hz * (1.75 + 6.5 * effort * effort + 18 * effort * exp(-11 * t))
            } else {
                let shifted = phase + 0.35 + 0.095 * sin(2 * .pi * 0.83 * t + offset)
                let pulse = Self.saw(shifted >= 1 ? shifted - 1 : shifted, step: step) - ramp
                wave = 0.48 * pulse + 0.35 * sin(2 * .pi * phase)
                cutoff = hz * (1.9 + 10 * effort * effort + 4 * effort * exp(-7 * t))
            }
            filter.cutoff(min(cutoff, 5400), sr: sr, q: bass ? 1.08 : 0.78)
            let sample = Float(coupling.high(tanh(filter.low(wave) * drive)) * envelope(i))
            out.l[i] = sample
            out.r[i] = sample
        }
    }

    /// PolyBLEP correction across a ramp reset keeps high notes from aliasing.
    private static func saw(_ phase: Double, step: Double) -> Double {
        var sample = 2 * phase - 1
        if phase < step {
            let x = phase / step - 1
            sample += x * x
        } else if phase > 1 - step {
            let x = (phase - 1) / step + 1
            sample -= x * x
        }
        return sample
    }
}
