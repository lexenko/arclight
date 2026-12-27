import Foundation

extension SoundPhrase {
    /// Polyphonic instruments synthesized locally from the editable notes.
    public enum SynthVoice: String, CaseIterable, Sendable {
        case strings, brass, drone, organ, choir, felt
        case guitar, synthbass, lead

        public var defaultDuration: Double {
            switch self {
            case .strings: return 3.2
            case .brass: return 2.8
            case .drone: return 6.0
            case .organ: return 3.0
            case .choir: return 3.6
            case .felt: return 4.2
            case .guitar: return 2.4
            case .synthbass: return 0.42
            case .lead: return 0.65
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
            case .guitar: return 0.004
            case .synthbass: return 0.007
            case .lead: return 0.018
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
            case .guitar: return 0.16
            case .synthbass: return 0.095
            case .lead: return 0.18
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
            case .guitar: return 40...84
            case .synthbass: return 24...60
            case .lead: return 45...88
            }
        }
    }

    /// Resolve the timing and pitch once for the selected voice. The per-sample
    /// loops share the envelope and glide but keep their own oscillators and filters.
    struct SynthNote {
        private let voice: SynthVoice
        private let seed: UInt64
        private let glideSamples: Int
        private let glideDelta: Double
        private let useGlide: Bool
        let sr = Stereo.rate
        let midi: Double
        let frequency: Double
        let effort: Double
        let sampleCount: Int
        let holdSamples: Int
        let attackSamples: Int

        init(_ voice: SynthVoice, note: Note, available: Double) {
            self.voice = voice
            seed = note.seed
            midi = note.pitch
            frequency = SoundSynth.frequency(midi: note.pitch)
            effort = min(1.0, max(0.0, note.effort))
            let gate = min(note.gate ?? voice.defaultDuration, available)
            let hold = max(0.05, gate > 0 ? gate : voice.defaultDuration)
            sampleCount = max(2, Int(((hold + voice.releaseDuration) * sr).rounded()))
            holdSamples = Int((hold * sr).rounded())
            let attack = max(0.004, min(hold * 0.92, note.attack ?? voice.defaultAttack))
            attackSamples = max(1, Int((attack * sr).rounded()))
            glideSamples = max(1, Int((note.glideSeconds * sr).rounded()))
            glideDelta = note.glideFrom.map { $0 - note.pitch } ?? 0
            useGlide = note.glideFrom != nil && note.glideSeconds > 0 && abs(glideDelta) > 0.0001
        }

        func render(translate: String?) -> Stereo {
            var out = Stereo(count: sampleCount)
            var rng = SoundSynth.SplitMix(seed: seed &+ UInt64((midi * 100).rounded()) &* 2654435761)
            switch voice {
            case .strings: renderStrings(rng: &rng, into: &out)
            case .brass: renderBrass(rng: &rng, into: &out)
            case .drone: renderDrone(rng: &rng, into: &out)
            case .organ: renderOrgan(rng: &rng, into: &out)
            case .choir: renderChoir(rng: &rng, into: &out)
            case .felt: renderFelt(rng: &rng, into: &out)
            case .guitar: renderGuitar(rng: &rng, into: &out)
            case .synthbass, .lead: renderOscillator(bass: voice == .synthbass, rng: &rng, into: &out)
            }
            if voice != .synthbass { addEarlyReflections(&out) }
            if translate == "small" { applySmallSpeaker(&out) }
            return out
        }

        func glide(_ i: Int) -> Double {
            guard useGlide, i < glideSamples else { return 1 }
            let u = Double(i) / Double(glideSamples)
            let s = u * u * (3 - 2 * u)
            return pow(2.0, glideDelta * s / 12.0)
        }

        func envelope(_ i: Int) -> Double {
            let attack: Double
            if i < attackSamples {
                let x = Double(i) / Double(attackSamples)
                attack = 0.5 - 0.5 * cos(.pi * x)
            } else {
                attack = 1
            }
            return attack * release(i, exponent: 1.8)
        }

        func release(_ i: Int, exponent: Double) -> Double {
            guard i > holdSamples else { return 1 }
            let remaining = max(1, sampleCount - holdSamples)
            let x = min(1.0, Double(i - holdSamples) / Double(remaining))
            return pow(1.0 - x, exponent)
        }
    }
}

private extension SoundPhrase.SynthNote {
    /// A small deterministic stereo early-reflection halo shared by the sustained voices.
    func addEarlyReflections(_ out: inout Stereo) {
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
    func applySmallSpeaker(_ out: inout Stereo) {
        let n = out.count
        guard n > 0 else { return }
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

extension SoundPhrase.SynthNote {
    func renderDrone(rng: inout SoundSynth.SplitMix, into out: inout Stereo) {
        var ph0 = rng.unit(), ph1 = rng.unit(), ph2 = rng.unit(), ph3 = rng.unit(), ph4 = rng.unit()
        var fltL = SoundSynth.SVF(), fltR = SoundSynth.SVF()
        var airL = SoundSynth.SVF(), airR = SoundSynth.SVF()
        airL.cutoff(360.0, sr: sr, q: 0.7)
        airR.cutoff(380.0, sr: sr, q: 0.7)
        let cutScale = pow(2.0, 2.3 * (effort - 0.5))
        let drive = 0.6 + 1.1 * effort
        let overMix = 0.18 + 0.24 * effort
        let airMix = 0.010 + 0.042 * effort
        let fifthTilt = 1.12 - 0.24 * effort

        for i in 0..<sampleCount {
            let t = Double(i) / sr
            let env = envelope(i)
            let breath = 0.5 + 0.5 * sin(2 * .pi * 0.16 * t + 0.4)
            let gf = glide(i)
            ph0 += (frequency * gf) / sr
            ph1 += (frequency * 1.0025 * gf) / sr
            ph2 += (frequency * 1.498 * gf) / sr
            ph3 += (frequency * 1.502 * gf) / sr
            ph4 += (frequency * 2.003 * gf) / sr
            let f0 = sin(2 * .pi * ph0)
            let f1 = sin(2 * .pi * ph1)
            let fifthL = sin(2 * .pi * ph2) * 0.34 * fifthTilt
            let fifthR = sin(2 * .pi * ph3) * 0.34 * fifthTilt
            let dt4 = (frequency * 2.003 * gf) / sr
            let over = SoundSynth.blSaw(ph4 - floor(ph4), dt4) * overMix * (0.65 + 0.35 * breath)
            let cut = min(2600.0, max(110.0, frequency * (1.5 + 2.7 * breath) * cutScale))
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
}
