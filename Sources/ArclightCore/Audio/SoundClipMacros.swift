import Foundation

/// Reversible beginner-friendly Tone and Distance/Space macros built directly on existing `AudioRef` DSP fields.
public enum SoundClipMacros {
    /// Preset space tuples: Dry, Room, Hall, Cathedral.
    public enum SpacePreset: String, CaseIterable, Hashable, Identifiable, Sendable {
        case dry
        case room
        case hall
        case cathedral

        public var id: String { rawValue }

        public var title: String {
            switch self {
            case .dry: return "Dry"
            case .room: return "Room"
            case .hall: return "Hall"
            case .cathedral: return "Cathedral"
            }
        }

        public var tuple: (reverb: Double?, space: String?, width: Double?) {
            switch self {
            case .dry: return (nil, nil, nil)
            case .room: return (0.16, "room", 0.95)
            case .hall: return (0.27, "hall", 1.10)
            case .cathedral: return (0.38, "cathedral", 1.25)
            }
        }
    }

    public enum ToneState: Equatable, Sendable {
        case macro(Double)
        case custom
    }

    public enum SpaceState: Equatable, Sendable {
        case preset(SpacePreset)
        case custom
    }

    private static let warmLPStart = 19_000.0
    private static let warmLPEnd = 2_800.0
    private static let brightHPStart = 20.0
    private static let brightHPEnd = 140.0

    /// Compute the exact DSP fields produced by a Tone macro amount in `-1...1`.
    public static func toneFields(for amount: Double) -> (lowpass: Double?, highpass: Double?, eq: [Double]?) {
        let clamped = min(1, max(-1, amount.isFinite ? amount : 0))
        if abs(clamped) < 0.005 {
            return (nil, nil, nil)
        }
        if clamped < 0 {
            let t = -clamped
            let lp = (warmLPStart * pow(warmLPEnd / warmLPStart, t)).rounded()
            let eq = [
                (2.0 * t).rounded(places: 2),
                0.0,
                (-3.0 * t).rounded(places: 2),
            ]
            return (lp, nil, eq)
        } else {
            let t = clamped
            let hp = (brightHPStart * pow(brightHPEnd / brightHPStart, t)).rounded()
            let eq = [
                (-1.0 * t).rounded(places: 2),
                0.0,
                (3.0 * t).rounded(places: 2),
            ]
            return (nil, hp, eq)
        }
    }

    /// Apply Tone macro (`-1...1`) to an `AudioRef`, touching only `lowpass`, `highpass`, and `eq`.
    public static func applyTone(_ amount: Double, to ref: inout AudioRef) {
        let fields = toneFields(for: amount)
        ref.lowpass = fields.lowpass
        ref.highpass = fields.highpass
        ref.eq = fields.eq
    }

    /// Recognize whether an `AudioRef`'s tone fields match the Tone macro or are Custom.
    public static func recognizeTone(_ ref: AudioRef) -> ToneState {
        let lp = ref.lowpass.flatMap { $0 < 19_000 ? $0 : nil }
        let hp = ref.highpass.flatMap { $0 > 20 ? $0 : nil }
        let eq: [Double]? = {
            guard let bands = ref.eq, bands.count == 3 else { return nil }
            return bands.contains(where: { abs($0) >= 0.01 }) ? bands : nil
        }()

        if lp == nil && hp == nil && eq == nil {
            return .macro(0)
        }
        if let lp, hp == nil, let eq {
            guard lp >= warmLPEnd - 5, lp <= warmLPStart + 5 else { return .custom }
            let t = log(lp / warmLPStart) / log(warmLPEnd / warmLPStart)
            guard (0...1.02).contains(t) else { return .custom }
            let expected = toneFields(for: -min(1, max(0, t)))
            if let expLP = expected.lowpass, let expEQ = expected.eq,
                abs(expLP - lp) <= max(25, lp * 0.015),
                abs(expEQ[0] - eq[0]) <= 0.08,
                abs(expEQ[1] - eq[1]) <= 0.08,
                abs(expEQ[2] - eq[2]) <= 0.08
            {
                return .macro(-min(1, max(0, t)))
            }
            return .custom
        }
        if let hp, lp == nil, let eq {
            guard hp >= brightHPStart - 1, hp <= brightHPEnd + 2 else { return .custom }
            let t = log(hp / brightHPStart) / log(brightHPEnd / brightHPStart)
            guard (0...1.02).contains(t) else { return .custom }
            let expected = toneFields(for: min(1, max(0, t)))
            if let expHP = expected.highpass, let expEQ = expected.eq,
                abs(expHP - hp) <= max(2, hp * 0.025),
                abs(expEQ[0] - eq[0]) <= 0.08,
                abs(expEQ[1] - eq[1]) <= 0.08,
                abs(expEQ[2] - eq[2]) <= 0.08
            {
                return .macro(min(1, max(0, t)))
            }
            return .custom
        }
        return .custom
    }

    /// Apply a Space preset to an `AudioRef`, touching only `reverb`, `space`, and `width`.
    public static func applySpace(_ preset: SpacePreset, to ref: inout AudioRef) {
        let t = preset.tuple
        ref.reverb = t.reverb
        ref.space = t.space
        ref.width = t.width
    }

    /// Recognize whether an `AudioRef`'s space fields match a SpacePreset or are Custom (including `plate`).
    public static func recognizeSpace(_ ref: AudioRef) -> SpaceState {
        let rev = ref.reverb ?? 0
        let width = ref.width ?? 1
        if rev <= 0.005 {
            if abs(width - 1) <= 0.01 && (ref.space == nil || ref.reverb == nil) {
                return .preset(.dry)
            }
            return .custom
        }
        let sp = ref.space ?? "hall"
        for preset in SpacePreset.allCases where preset != .dry {
            let t = preset.tuple
            if let pr = t.reverb, let ps = t.space, let pw = t.width,
                sp == ps, abs(rev - pr) <= 0.015, abs(width - pw) <= 0.02
            {
                return .preset(preset)
            }
        }
        return .custom
    }

    /// Approximate log-frequency magnitude response in dB at frequency `hz` (20…20000 Hz)
    /// derived from the actual `lowpass`, `highpass`, and 3-band `eq` fields (`120 Hz`, `1 kHz`, `6.5 kHz`).
    public static func approximateResponseDB(for ref: AudioRef, at hz: Double) -> Double {
        var db = 0.0
        if let hp = ref.highpass, hp > 20, hz < hp {
            let octaves = log2(hp / max(hz, 1))
            db -= min(24, octaves * 12)
        }
        if let lp = ref.lowpass, lp < 19_000, hz > lp {
            let octaves = log2(hz / max(lp, 1))
            db -= min(24, octaves * 12)
        }
        if let eq = ref.eq, eq.count == 3 {
            // Low shelf @ 120 Hz
            let lowWeight = 1.0 / (1.0 + pow(hz / 120.0, 2.0))
            db += eq[0] * lowWeight
            // Mid bell @ 1000 Hz
            let midOct = log2(max(hz, 1) / 1000.0)
            let midWeight = exp(-midOct * midOct * 1.4)
            db += eq[1] * midWeight
            // High shelf @ 6500 Hz
            let highWeight = 1.0 / (1.0 + pow(6500.0 / max(hz, 1), 2.0))
            db += eq[2] * highWeight
        }
        return min(18, max(-24, db))
    }
}
