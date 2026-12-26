import Foundation

/// Musical plan compiler: turns a tempo curve, named harmony, voice-leading and an optional
/// answer or counted roll into ordinary editable `SoundPhrase` WAV parts.
public struct ScorePlan: Sendable {
    public enum Play: String, Sendable {
        case harmony, answer, roll
    }

    public struct Clock: Sendable {
        public let shape: String
        public let from: Double
        public let to: Double
        public let beats: Double?
        public let bpm: [Double]
        public let tempo: TempoMap?
        public let roll: TempoMap.Roll?
        public var end: Double { to }
    }

    public struct Harmony: Sendable {
        public let key: String
        public let chords: [String]
        public let beats: [Double]
        public let voicing: String
        public let commonTones: String
        public var totalBeats: Double { beats.reduce(0, +) }

        // Preserve the original spelling for plan hashes and reports. Reuse the parsed
        // harmony for every part instead of parsing the same symbols for each voice.
        let style: VoiceLeading.Voicing
        let ties: VoiceLeading.CommonTones
        let parsedKey: VoiceLeading.Key
        let parsedChords: [VoiceLeading.Chord]

        init(
            key: String, chords: [String], beats: [Double], style: VoiceLeading.Voicing,
            ties: VoiceLeading.CommonTones, parsedKey: VoiceLeading.Key
        ) throws {
            self.key = key
            self.chords = chords
            self.beats = beats
            self.style = style
            self.ties = ties
            self.parsedKey = parsedKey
            voicing = style.rawValue
            commonTones = ties.rawValue
            parsedChords = try chords.map { try VoiceLeading.parseChord($0, in: parsedKey) }
        }
    }

    public struct Part: Sendable {
        public let id: String
        public let role: String
        public let voice: String
        public let play: Play
        public let replace: Bool
        public let voices: Int
        public let range: ClosedRange<Double>?
        public let peak: Double
        public let pan: Double
        public let attack: Double?
        public let translate: String?
        // Answer
        public let source: String?
        public let delayBeats: Double
        public let motion: String
        public let whereGap: String
        public let maxLeap: Double
        // Roll
        public let pitch: Double?
        public let pitches: [Double]?
        public let pattern: [Double]?
        public let gate: Double?
        /// Optional clip-level mix fields passed through untouched (gain, reverb, space, duck…).
        public let mixFields: [String: JSONValue]
    }

    public struct CompiledPart: Sendable {
        public let id: String
        public let role: String
        public let voice: String
        public let play: Play
        public let replace: Bool
        public let at: Double
        public let phrase: SoundPhrase
        public let peak: Double
        public let range: ClosedRange<Double>
        public let sceneStart: Double
        public let sceneEnd: Double
        public let warnings: [String]
        public let lane: [VoiceLeading.LaneNote]
        public let voicings: [VoiceLeading.VoicedChord]
        public let extra: [String: JSONValue]
    }

    public struct Result: Sendable {
        public let id: String
        public let seed: Int
        public let hash: String
        public let clock: Clock
        public let harmony: Harmony?
        public let parts: [CompiledPart]
        public let warnings: [String]

        public var text: String {
            var lines: [String] = []
            lines.append("plan '\(id)' hash \(hash)")
            if let map = clock.tempo {
                let bpm: String =
                    abs(map.startBPM - map.endBPM) < 1e-9
                    ? "\(Format.number(map.startBPM)) BPM"
                    : "\(Format.number(map.startBPM))→\(Format.number(map.endBPM)) BPM"
                lines.append(
                    "clock \(Format.number(clock.from))–\(Format.number(clock.end))s · \(Format.number(map.beats.rounded(places: 3))) beats · \(map.shape.rawValue) \(bpm)"
                )
            } else if let roll = clock.roll {
                lines.append(
                    "clock \(Format.number(clock.from))–\(Format.number(clock.end))s · roll \(roll.count) events · spacing \(Format.number(roll.firstSpacing))→\(Format.number(roll.lastSpacing))s · γ \(Format.number(roll.gamma.rounded(places: 3)))"
                )
            }
            if let harmony {
                let chords = harmony.chords.enumerated().map {
                    "\($0.element) \(Format.number(harmony.beats[$0.offset]))b"
                }
                lines.append(
                    "harmony \(harmony.key) · \(chords.joined(separator: " · ")) · \(harmony.voicing), commonTones \(harmony.commonTones)"
                )
            }
            for part in parts {
                var line =
                    "part \(part.id) (\(part.role)) \(part.voice) \(part.play.rawValue): \(part.phrase.notes.count) notes · \(Format.number(part.sceneStart))–\(Format.number(part.sceneEnd))s · peak \(Format.number(part.peak)) dBFS"
                if part.phrase.notes.count > 1 {
                    let ties =
                        part.play == .harmony
                        ? (part.voicings.count * (part.voicings.first?.notes.count ?? 0) - part.phrase.notes.count)
                        : 0
                    if ties > 0 { line += " · \(ties) tied lanes" }
                }
                lines.append(line)
                if !part.lane.isEmpty {
                    let marks = part.lane.prefix(6).map { note -> String in
                        let t = clock.tempo.map { $0.time(forBeat: note.startBeat) } ?? (clock.from + note.startBeat)
                        return "\(Format.number(t.rounded(places: 2)))s:\(note.midi)"
                    }
                    lines.append("  landmarks " + marks.joined(separator: " ") + (part.lane.count > 6 ? " …" : ""))
                }
                lines += part.warnings.map { "  warning: " + $0 }
            }
            lines += warnings.map { "warning: " + $0 }
            return lines.joined(separator: "\n")
        }
    }

    public let id: String
    public let seed: Int
    public let clock: Clock
    public let harmony: Harmony?
    public let parts: [Part]

    // Preview and commit compare the same quantized timings, including the original chord spelling.
    func planHash(_ parts: [CompiledPart]) throws -> String {
        var hash = PerformanceHash()
        func mixNumber(_ value: Double, scale: Double = 1000) throws {
            guard let integer = Int(exactly: (value * scale).rounded()) else {
                throw ModelError.invalid("Score value is too large to represent.")
            }
            hash.mix(integer)
        }
        func mixString(_ text: String) {
            hash.mixBytes(text)
            hash.mix(-1)
        }
        mixString(id)
        hash.mix(seed)
        mixString(clock.shape)
        try mixNumber(clock.from)
        try mixNumber(clock.to)
        for bpm in clock.bpm { try mixNumber(bpm, scale: 100) }
        if let roll = clock.roll {
            hash.mix(roll.count)
            try mixNumber(roll.firstSpacing, scale: 10000)
            try mixNumber(roll.lastSpacing, scale: 10000)
        }
        if let harmony {
            mixString(harmony.key)
            mixString(harmony.voicing)
            mixString(harmony.commonTones)
            for (index, chord) in harmony.chords.enumerated() {
                mixString(chord)
                try mixNumber(harmony.beats[index])
            }
        }
        for part in parts {
            mixString(part.id)
            mixString(part.voice)
            try mixNumber(part.at)
            for row in part.phrase.notes {
                for value in row { try mixNumber(value) }
                hash.mix(-2)
            }
        }
        return String(format: "%016llx", hash.value)
    }
}
