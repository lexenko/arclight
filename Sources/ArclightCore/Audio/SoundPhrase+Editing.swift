import ArclightPrompts
import Foundation

extension SoundPhrase {
    /// The second field of a recorded hit is a tuning offset. Treating it as a MIDI
    /// pitch would label an unshifted kick as C−1 and allow invalid transpositions.
    public struct Instrument: Sendable {
        public let pitched: Bool
        public let pitchRange: ClosedRange<Double>
        public let defaultGate: Double?
    }

    /// One lookup for the editor, score compiler and renderer. A recorded
    /// source is resolved separately because its limits depend on the takes.
    enum BuiltInVoice {
        case synth(SynthVoice)
        case played(PlayedInstrument)
        case contact(ContactVoice)

        init?(_ name: String) {
            if let voice = SynthVoice(rawValue: name) {
                self = .synth(voice)
            } else if let voice = PlayedInstrument(rawValue: name) {
                self = .played(voice)
            } else if let voice = ContactVoice(rawValue: name) {
                self = .contact(voice)
            } else {
                return nil
            }
        }

        var instrument: Instrument {
            switch self {
            case .synth(let voice):
                return Instrument(pitched: true, pitchRange: voice.pitchRange, defaultGate: voice.defaultDuration)
            case .played(let voice):
                return Instrument(pitched: true, pitchRange: voice.pitchRange, defaultGate: voice.defaultDuration)
            case .contact:
                return Instrument(pitched: false, pitchRange: -1...1, defaultGate: nil)
            }
        }
    }

    public var instrument: Instrument {
        if let voice {
            if let builtIn = BuiltInVoice(voice) { return builtIn.instrument }
            let roots = Self.recorded[voice]?.map(\.midi) ?? []
            if let lo = roots.min(), let hi = roots.max(), hi > 0 {
                return Instrument(pitched: true, pitchRange: (lo - 24)...(hi + 24), defaultGate: nil)
            }
        }
        return Instrument(pitched: false, pitchRange: -24...24, defaultGate: nil)
    }

    /// Use the very same catalogs as render(). Grouping voices by source lets
    /// users try a played instrument in place of a synthesized part and vice versa.
    public struct VoiceFamily: Sendable {
        public let title: String
        public let names: [String]
    }

    private static let recorded = Dictionary(grouping: InstrumentTake.all, by: \.voice)
    private static let pitchedVoices = [
        VoiceFamily(title: "Recorded", names: recorded.filter { $0.value.contains { $0.midi > 0 } }.keys.sorted()),
        VoiceFamily(title: "Played", names: PlayedInstrument.allCases.map(\.rawValue)),
        VoiceFamily(title: "Synthesized", names: SynthVoice.allCases.map(\.rawValue)),
    ]
    static let pitchedVoiceNames = Set(pitchedVoices.flatMap(\.names))
    private static let hitVoices = [
        VoiceFamily(title: "Percussion", names: recorded.filter { $0.value.allSatisfy { $0.midi == 0 } }.keys.sorted()),
        VoiceFamily(title: "Contact", names: ContactVoice.allCases.map(\.rawValue)),
        VoiceFamily(title: "Motion", names: MotionRecording.allCases.map(\.id)),
        VoiceFamily(title: "Foley", names: Foley.recordings.map(\.id).sorted()),
    ]

    public var voiceFamilies: [VoiceFamily] {
        instrument.pitched ? Self.pitchedVoices : Self.hitVoices
    }

    public func supportsVoice(_ name: String) -> Bool {
        guard texture == nil, voiceFamilies.contains(where: { $0.names.contains(name) }) else { return false }
        let limits = revoiced(name).instrument.pitchRange
        return notes.allSatisfy { $0.count >= 2 && limits.contains($0[1]) }
    }

    /// An audition uses the same recipe and articulation as a committed instrument change.
    public func revoiced(_ name: String) -> SoundPhrase {
        SoundPhrase(
            voice: name, bpm: bpm, notes: notes, texture: texture,
            dynamics: dynamics, effort: effort, glideMs: glideMs, legato: legato, translate: translate, seed: seed)
    }

    public func replacingNotes(_ rows: [[Double]]) -> SoundPhrase {
        SoundPhrase(
            voice: voice, sample: sample, slice: slice, bpm: bpm, notes: rows, texture: texture,
            dynamics: dynamics, effort: effort, glideMs: glideMs, legato: legato, translate: translate, seed: seed)
    }
}
