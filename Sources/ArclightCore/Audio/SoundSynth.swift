import Foundation

public enum SoundSynth {
    static func frequency(midi: Double) -> Double {
        440 * pow(2, (midi - 69) / 12)
    }

    public enum Preset: String, CaseIterable, Sendable {
        // The tool enumerates these in declaration order. Lead with continuous materials.
        case rotor, drag, wind, rain, night, thunder, clockwork, bowl, swell, tension, horizon, heartbeat,
            reverse, vacuum, sub, impact, boom, hit, bell, pad, braam, breath, chalk, slate, whoosh, swipe, riser,
            click, tick, blip, beep, ding, chime, success, error, glitch, typing, sparkle, drop, pop, bloop

        public var about: String {
            switch self {
            case .rotor: return "rotating blades and bearing noise, coasting to rest in the last quarter (2–12 s)"
            case .drag: return "dry surface friction with an uneven pickup and a soft stop (0.2–2 s)"
            case .whoosh: return "airy pass-by for moves and transitions (0.6–1.2 s)"
            case .swipe: return "short fast swish for slides and wipes (0.2–0.4 s)"
            case .riser: return "noise + rising tone that builds tension into a reveal (1–4 s)"
            case .reverse: return "reverse-cymbal swell that cuts off at its end (put the end on the hit) (1–2 s)"
            case .impact: return "deep cinematic hit with a tail, for titles landing (1–2 s)"
            case .boom: return "low sub drop, a big rumble (1.5–3 s)"
            case .hit: return "tight punchy thud for snaps and cuts (0.2–0.4 s)"
            case .pop: return "short electronic pitch drop for stylized UI (0.08–0.15 s)"
            case .click: return "UI click / button press (0.03–0.06 s)"
            case .tick: return "very short tick, e.g. counters or a clock (0.02 s)"
            case .blip: return "soft digital blip for icons and bullets (0.1 s)"
            case .beep: return "plain electronic beep (0.15–0.3 s)"
            case .ding: return "bright bell ding, notification (0.8–1.5 s)"
            case .chime: return "soft glassy chime with a long ring (1.5–2.5 s)"
            case .success: return "two rising notes: done / success (0.5 s)"
            case .error: return "two low buzzy notes: wrong / error (0.4 s)"
            case .glitch: return "digital stutter bursts (0.3–0.8 s)"
            case .typing: return "keyboard clatter for typing text on (as long as the text types)"
            case .sparkle: return "high twinkles, magic / shine (0.8–1.5 s)"
            case .drop: return "falling pitch sweep, e.g. something leaving (0.4–0.8 s)"
            case .bloop: return "cartoon synth bubble falling from 420 to 150 Hz (0.12–0.25 s)"
            case .sub: return "soft sub thump felt more than heard, ~55 Hz, no click (0.5–1 s)"
            case .pad: return "warm dark sustained chord that swells in and out, a bed under a moment (2–8 s)"
            case .bell: return "soft low felt-mallet bell, warm, slow ring (1.5–3 s)"
            case .swell: return "warm orchestral harmonic crescendo that blooms into a peak and breathes out (2–8 s)"
            case .vacuum:
                return "reverse breath and sub suction that snaps to silence at its end before a cut (0.8–3 s)"
            case .tension: return "dark bowed harmonic shimmer over a low beating drone for suspense (3–10 s)"
            case .horizon: return "vast deep resonant fifth and airy halo for awe, night skies or distance (3–12 s)"
            case .heartbeat: return "muffled intimate double pulse with low interior resonance (1.5–4 s)"
            case .braam: return "deep cinematic brass-sub resonance with dark harmonics and controlled tail (2–5 s)"
            case .chalk: return "single brittle chalk stroke on slate with intermittent squeaks (0.2–1 s)"
            case .slate: return "continuous chalk or graphite rub with a dusty release (1–4 s)"
            case .breath: return "close unvoiced inhale and softer exhale (1–6 s)"
            case .bowl: return "bowed singing bowl with a slowly beating glassy ring (3–12 s)"
            case .wind: return "open outdoor wind with drifting gusts, no birds (5–30 s)"
            case .rain: return "rain heard indoors, soft patter and individual drops on glass (5–30 s)"
            case .night: return "still interior room tone with low architectural resonance (5–30 s)"
            case .clockwork: return "mechanical escapement, alternating tick and tock over fine gear whir (1–10 s)"
            case .thunder: return "distant rolling thunder with receding reflections (3–10 s)"
            }
        }

        public var defaultDuration: Double {
            switch self {
            case .rotor: return 4
            case .drag: return 0.8
            case .whoosh: return 0.8
            case .swipe: return 0.3
            case .riser: return 2
            case .reverse: return 1.5
            case .impact: return 1.5
            case .boom: return 2
            case .hit: return 0.3
            case .pop: return 0.12
            case .click: return 0.04
            case .tick: return 0.02
            case .blip: return 0.1
            case .beep: return 0.2
            case .ding: return 1.2
            case .chime: return 2
            case .success: return 0.55
            case .error: return 0.45
            case .glitch: return 0.5
            case .typing: return 1.5
            case .sparkle: return 1.2
            case .drop: return 0.6
            case .bloop: return 0.18
            case .sub: return 0.7
            case .pad: return 4
            case .bell: return 2.2
            case .swell: return 4
            case .vacuum: return 1.6
            case .tension: return 5
            case .horizon: return 6
            case .heartbeat: return 2.4
            case .braam: return 3
            case .chalk: return 0.55
            case .slate: return 2
            case .breath: return 3.5
            case .bowl: return 6
            case .wind, .rain, .night: return 10
            case .clockwork: return 4
            case .thunder: return 6
            }
        }
    }

    public static let sampleRate = 48000.0

    public static func render(
        _ p: Preset, duration: Double? = nil, pitch: Double = 0, seed: UInt64 = 1, soft: Double = 0
    ) -> [Float] {
        let raw = renderRaw(p, duration: duration, pitch: pitch, seed: seed)
        let s = min(1, max(0, soft))
        guard s > 0.001 else { return raw }
        let cutoff = 12000 * pow(500.0 / 12000, s)
        let a = Float(1 - exp(-2 * .pi * cutoff / sampleRate))
        var out = raw
        var z1: Float = 0, z2: Float = 0
        let attack = max(1, Int(s * 0.04 * sampleRate))
        for i in out.indices {
            z1 += a * (out[i] - z1); z2 += a * (z1 - z2)
            out[i] = z2 * (i < attack ? Float(i) / Float(attack) : 1)
        }
        return normalized(declick(out))
    }

    static func renderRaw(_ p: Preset, duration: Double? = nil, pitch: Double = 0, seed: UInt64 = 1) -> [Float] {
        let d = min(30, max(0.01, duration ?? p.defaultDuration))
        var context = RenderContext(duration: d, sr: sampleRate, pitch: pitch, seed: seed)
        renderPreset(p, into: &context)
        return normalized(declick(context.out))
    }

    public static func write(
        _ p: Preset, duration: Double?, pitch: Double, seed: UInt64, soft: Double = 0, name: String?,
        store: ProjectStore
    ) throws -> String {
        let asset = try store.createAsset(name: AudioFiles.slug(name ?? p.rawValue) + ".wav") { url in
            try AudioFiles.writeWAV(
                render(p, duration: duration, pitch: pitch, seed: seed, soft: soft), sampleRate: sampleRate, to: url)
        }
        ImageAI.log(store, op: "synth", model: "arclight", prompt: p.rawValue, source: nil, asset: asset)
        return asset
    }

    // Bandlimited sawtooth (polyBLEP): tames the aliasing of the naive saw at high pitches.
    static func blSaw(_ ph: Double, _ dt: Double) -> Double {
        let t = ph - floor(ph)
        return 2 * t - 1 - polyBLEP(t, dt)
    }

    static func polyBLEP(_ t: Double, _ dt: Double) -> Double {
        guard dt > 0, dt < 1 else { return 0 }
        if t < dt { let x = t / dt; return x + x - x * x - 1 }
        if t > 1 - dt { let x = (t - 1) / dt; return x * x + x + x + 1 }
        return 0
    }

    static func declick(_ s: [Float]) -> [Float] {
        var s = s
        let m = min(s.count / 2, Int(0.002 * sampleRate))
        for i in 0..<m {
            let g = Float(i) / Float(max(1, m))
            s[i] *= g; s[s.count - 1 - i] *= g
        }
        return s
    }

    static func normalized(_ s: [Float]) -> [Float] {
        let peak = s.reduce(0) { max($0, abs($1)) }
        guard peak > 1e-6 else { return s }
        let g = 0.89 / peak
        return s.map { $0 * g }
    }

    struct SVF {
        var low = 0.0, bandState = 0.0
        var f = 0.1, q = 1.0
        mutating func cutoff(_ hz: Double, sr: Double, q res: Double) {
            f = 2 * sin(.pi * min(hz, sr / 6.5) / sr)
            q = 1 / max(0.5, res)
        }
        private mutating func step(_ x: Double) -> (Double, Double, Double) {
            low += f * bandState
            let high = x - low - q * bandState
            bandState += f * high
            return (low, bandState, high)
        }
        mutating func band(_ x: Double) -> Double { step(x).1 }
        mutating func low(_ x: Double) -> Double { step(x).0 }
        mutating func high(_ x: Double) -> Double { step(x).2 }
    }

    struct SplitMix {
        var state: UInt64
        init(seed: UInt64) { state = seed &+ 0x9E37_79B9_7F4A_7C15 }
        mutating func next() -> UInt64 {
            state = state &+ 0x9E37_79B9_7F4A_7C15
            var z = state
            z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
            z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
            return z ^ (z >> 31)
        }
        mutating func unit() -> Double { Double(next() >> 11) / Double(1 << 53) }
        mutating func noise() -> Double { unit() * 2 - 1 }
    }
}
