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
                        ? (part.voicings.count * part.voicings.first!.notes.count - part.phrase.notes.count)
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

    // MARK: - Parsing

    private static func isNull(_ value: JSONValue?) -> Bool {
        guard let value else { return true }
        if case .null = value { return true }
        return false
    }

    private static func number(_ value: JSONValue?, _ name: String) throws -> Double {
        guard let value, case .number(let n) = value, n.isFinite else {
            throw ModelError.invalid("\(name) needs a finite number.")
        }
        return n
    }

    private static func optionalNumber(_ value: JSONValue?, _ name: String) throws -> Double? {
        guard !isNull(value) else { return nil }
        return try number(value, name)
    }

    private static func integer(_ value: JSONValue?, _ name: String) throws -> Int {
        let n = try number(value, name)
        guard n.rounded() == n, abs(n) < 1e9 else { throw ModelError.invalid("\(name) needs a whole number.") }
        return Int(n)
    }

    private static func optionalBool(_ value: JSONValue?, _ name: String) throws -> Bool? {
        guard !isNull(value) else { return nil }
        guard case .bool(let b) = value! else { throw ModelError.invalid("\(name) needs true or false.") }
        return b
    }

    private static func numberArray(_ value: JSONValue?, _ name: String) throws -> [Double] {
        guard let array = value?.array else { throw ModelError.invalid("\(name) needs an array of numbers.") }
        return try array.enumerated().map { index, item in
            guard case .number(let n) = item, n.isFinite else {
                throw ModelError.invalid("\(name)[\(index)] needs a finite number.")
            }
            return n
        }
    }

    private static let passthroughKeys: Set<String> = [
        "gain", "fadeIn", "fadeOut", "reverb", "space", "duck", "eq", "width", "minimumIntensity", "follow",
    ]

    public init(json: JSONValue) throws {
        guard let root = json.object else { throw ModelError.invalid("sound_score needs an object request.") }
        if let idValue = root["id"], !Self.isNull(idValue) {
            guard case .string(let s) = idValue, !s.isEmpty, s.count <= 90 else {
                throw ModelError.invalid("id needs 1…90 characters.")
            }
            id = s
        } else {
            id = "score"
        }
        if let seedValue = root["seed"], !Self.isNull(seedValue) {
            seed = try Self.integer(seedValue, "seed")
        } else {
            seed = 1
        }
        guard let clockObject = root["clock"]?.object else {
            throw ModelError.invalid("sound_score needs clock {from, to/beats, shape, bpm or roll}.")
        }
        clock = try Self.parseClock(clockObject)
        if let harmonyValue = root["harmony"], !Self.isNull(harmonyValue) {
            let parsed = try Self.parseHarmony(harmonyValue)
            harmony = parsed
        } else {
            harmony = nil
        }
        guard let partValues = root["parts"]?.array, (1...12).contains(partValues.count) else {
            throw ModelError.invalid("sound_score needs 1…12 parts.")
        }
        var parsedParts: [Part] = []
        var seen = Set<String>()
        for (index, value) in partValues.enumerated() {
            let part = try Self.parsePart(value, index: index, clock: clock, harmony: harmony)
            guard seen.insert(part.id).inserted else {
                throw ModelError.invalid("Duplicate part id '\(part.id)'.")
            }
            parsedParts.append(part)
        }
        parts = parsedParts
    }

    private static func parseClock(_ object: [String: JSONValue]) throws -> Clock {
        let from = try optionalNumber(object["from"], "clock.from") ?? 0
        guard from >= 0 else { throw ModelError.invalid("clock.from must be at or after scene 0.") }
        let rawShape = object["shape"]?.string?.lowercased() ?? "constant"
        let bpmValue = object["bpm"]
        let hasTwoBPM = (bpmValue?.array?.count ?? 0) == 2
        let shapeRaw: String
        if rawShape == "constant" && hasTwoBPM {
            shapeRaw = "linearBPM"
        } else {
            shapeRaw = rawShape
        }
        if shapeRaw == "roll" {
            let toValue = try optionalNumber(object["to"], "clock.to")
            let duration = try optionalNumber(object["duration"], "clock.duration")
            let end: Double
            if let toValue, let duration {
                guard abs((toValue - from) - duration) <= max(0.002, duration * 0.005) else {
                    throw ModelError.invalid("Roll clock has conflicting to and duration.")
                }
                end = toValue
            } else if let toValue {
                end = toValue
            } else if let duration {
                end = from + duration
            } else {
                throw ModelError.invalid("Roll clock needs to or duration.")
            }
            guard end > from else { throw ModelError.invalid("Roll clock needs to after from.") }
            let count = try integer(object["count"], "clock.count")
            guard (2...512).contains(count) else {
                throw ModelError.invalid("Roll clock count needs 2…512 events.")
            }
            var first: Double?
            var last: Double?
            if let spacing = object["spacing"], !isNull(spacing) {
                if let pair = spacing.array {
                    guard pair.count == 2 else {
                        throw ModelError.invalid("clock.spacing needs [first, last] seconds.")
                    }
                    first = try number(pair[0], "clock.spacing[0]")
                    last = try number(pair[1], "clock.spacing[1]")
                } else if let single = try optionalNumber(spacing, "clock.spacing") {
                    first = single
                    last = single
                } else if let named = spacing.object {
                    first = try optionalNumber(named["first"] ?? named["start"], "clock.spacing.first")
                    last = try optionalNumber(named["last"] ?? named["end"], "clock.spacing.last")
                } else {
                    throw ModelError.invalid("clock.spacing needs [first, last] seconds.")
                }
            }
            if let f = try optionalNumber(object["firstSpacing"], "clock.firstSpacing") { first = f }
            if let l = try optionalNumber(object["lastSpacing"], "clock.lastSpacing") { last = l }
            guard let first, let last else {
                throw ModelError.invalid("Roll clock needs spacing [first, last] or firstSpacing/lastSpacing.")
            }
            let roll = try TempoMap.Roll(
                start: from, end: end, count: count, firstSpacing: first, lastSpacing: last)
            return Clock(
                shape: "roll", from: from, to: end, beats: nil, bpm: [], tempo: nil, roll: roll)
        }
        guard shapeRaw == "constant" || shapeRaw == "linearbpm" else {
            throw ModelError.invalid("clock.shape must be constant, linearBPM or roll.")
        }
        let shape: TempoMap.Shape = shapeRaw == "constant" ? .constant : .linearBPM
        var bpmList: [Double]
        if let array = bpmValue?.array {
            bpmList = try array.enumerated().map { index, item in
                guard case .number(let n) = item, n.isFinite else {
                    throw ModelError.invalid("clock.bpm[\(index)] needs a finite number.")
                }
                return n
            }
        } else if let single = try optionalNumber(bpmValue, "clock.bpm") {
            bpmList = [single]
        } else {
            throw ModelError.invalid("clock needs bpm.")
        }
        if shape == .constant, bpmList.count == 2, abs(bpmList[0] - bpmList[1]) < 1e-9 {
            bpmList = [bpmList[0]]
        }
        let end = try optionalNumber(object["to"], "clock.to")
        let beats = try optionalNumber(object["beats"], "clock.beats")
        let map = try TempoMap(start: from, end: end, beats: beats, shape: shape, bpm: bpmList)
        return Clock(
            shape: shape == .constant ? "constant" : "linearBPM", from: from, to: map.end, beats: map.beats,
            bpm: map.startBPM == map.endBPM ? [map.startBPM] : [map.startBPM, map.endBPM], tempo: map, roll: nil)
    }

    private static func parseHarmony(_ value: JSONValue) throws -> Harmony {
        guard let object = value.object else { throw ModelError.invalid("harmony needs an object.") }
        guard case .string(let key)? = object["key"], !key.isEmpty else {
            throw ModelError.invalid("harmony.key needs a key name such as \"D minor\".")
        }
        _ = try VoiceLeading.parseKey(key)
        guard let chordValues = object["chords"]?.array, (1...64).contains(chordValues.count) else {
            throw ModelError.invalid("harmony.chords needs 1…64 chord symbols.")
        }
        let chords: [String] = try chordValues.enumerated().map { index, item in
            guard case .string(let symbol) = item, !symbol.isEmpty else {
                throw ModelError.invalid("harmony.chords[\(index)] needs a chord symbol.")
            }
            return symbol
        }
        let beats = try numberArray(object["beats"], "harmony.beats")
        guard beats.count == chords.count else {
            throw ModelError.invalid("harmony.beats needs one length per chord (\(chords.count)).")
        }
        guard beats.allSatisfy({ $0 > 0 }) else {
            throw ModelError.invalid("harmony.beats must be positive.")
        }
        let voicing = object["voicing"]?.string ?? "open"
        guard voicing == "open" || voicing == "close" else {
            throw ModelError.invalid("harmony.voicing must be \"open\" or \"close\".")
        }
        var commonTones = "tie"
        if let raw = object["commonTones"], !isNull(raw) {
            if case .bool(let b) = raw {
                commonTones = b ? "tie" : "none"
            } else if case .string(let s) = raw {
                commonTones = s
            } else {
                throw ModelError.invalid("harmony.commonTones must be \"tie\" or \"none\".")
            }
        }
        guard ["tie", "none", "rearticulate"].contains(commonTones) else {
            throw ModelError.invalid("harmony.commonTones must be \"tie\" or \"none\".")
        }
        if commonTones == "rearticulate" { commonTones = "none" }
        let parsedKey = try VoiceLeading.parseKey(key)
        for symbol in chords { _ = try VoiceLeading.parseChord(symbol, in: parsedKey) }
        return Harmony(key: key, chords: chords, beats: beats, voicing: voicing, commonTones: commonTones)
    }

    private static func parsePart(
        _ value: JSONValue, index: Int, clock: Clock, harmony: Harmony?
    ) throws -> Part {
        guard let object = value.object else { throw ModelError.invalid("part \(index + 1) needs an object.") }
        guard case .string(let id)? = object["id"], !id.isEmpty, id.count <= 90 else {
            throw ModelError.invalid("Each part needs a unique id (1…90 characters).")
        }
        guard case .string(let voice)? = object["voice"], !voice.isEmpty else {
            throw ModelError.invalid("Part '\(id)' needs a voice.")
        }
        let play: Play
        if let raw = object["play"]?.string {
            guard let p = Play(rawValue: raw) else {
                throw ModelError.invalid("Part '\(id)' play must be harmony, answer or roll.")
            }
            play = p
        } else if clock.shape == "roll" {
            play = .roll
        } else if harmony != nil {
            play = .harmony
        } else {
            throw ModelError.invalid(
                "Part '\(id)' needs play: harmony or answer with harmony, or use a roll clock for play: roll.")
        }
        if clock.shape == "roll" {
            guard play == .roll else {
                throw ModelError.invalid("Roll clock parts use play: roll (part '\(id)').")
            }
            guard harmony == nil else {
                throw ModelError.invalid("Roll clock cannot be combined with harmony.")
            }
        } else {
            guard play != .roll else {
                throw ModelError.invalid("play: roll needs clock.shape \"roll\" (part '\(id)').")
            }
            if ContactVoice(rawValue: voice) != nil {
                throw ModelError.invalid("Use \(voice) for contacts with a roll clock and a pitch of zero.")
            }
            guard play == .harmony || play == .answer else {
                throw ModelError.invalid("Part '\(id)' has an unsupported play mode.")
            }
            guard harmony != nil else {
                throw ModelError.invalid("Parts playing \(play.rawValue) need harmony (part '\(id)').")
            }
        }
        let role = object["role"]?.string ?? "music"
        let replace = try optionalBool(object["replace"], "part.\(id).replace") ?? false
        let translate: String?
        if let raw = object["translate"]?.string {
            guard raw == "small" else { throw ModelError.invalid("Part '\(id)' translate supports only \"small\".") }
            translate = raw
        } else {
            translate = nil
        }
        var range: ClosedRange<Double>?
        if let rangeValue = object["range"], !isNull(rangeValue) {
            let pair = try numberArray(rangeValue, "part.\(id).range")
            guard pair.count == 2, pair[0] < pair[1], pair[0] >= 0, pair[1] <= 127 else {
                throw ModelError.invalid("Part '\(id)' range needs [low, high] MIDI notes inside 0…127.")
            }
            range = pair[0]...pair[1]
        }
        let peakDefault = play == .roll ? -15.0 : -16.0
        let peak = try optionalNumber(object["peak"], "part.\(id).peak") ?? peakDefault
        guard (-60 ... -1).contains(peak) else {
            throw ModelError.invalid("Part '\(id)' peak must be −60…−1 dBFS.")
        }
        let pan = try optionalNumber(object["pan"], "part.\(id).pan") ?? 0
        guard (-1...1).contains(pan) else { throw ModelError.invalid("Part '\(id)' pan must be −1…1.") }
        let attack = try optionalNumber(object["attack"], "part.\(id).attack")
        if let attack, !(0...30).contains(attack) {
            throw ModelError.invalid("Part '\(id)' attack must be 0…30 seconds.")
        }
        var mixFields: [String: JSONValue] = [:]
        for (key, item) in object where passthroughKeys.contains(key) && !isNull(item) {
            mixFields[key] = item
        }
        if play == .harmony {
            let voices = try optionalInteger(object["voices"], "part.\(id).voices") ?? 3
            guard (2...6).contains(voices) else {
                throw ModelError.invalid("Part '\(id)' voices must be 2…6 for harmony.")
            }
            if let voicesValue = object["voices"], !isNull(voicesValue), voices != 3,
                let r = range, r.upperBound - r.lowerBound < Double(voices - 1)
            {
                throw ModelError.invalid("Part '\(id)' range is too narrow for \(voices) voices.")
            }
            return Part(
                id: id, role: role, voice: voice, play: play, replace: replace, voices: voices, range: range,
                peak: peak, pan: pan, attack: attack, translate: translate, source: nil, delayBeats: 0,
                motion: "contrary", whereGap: "all", maxLeap: 5, pitch: nil, pitches: nil, pattern: nil, gate: nil,
                mixFields: mixFields)
        }
        if play == .answer {
            if let rawVoices = try optionalInteger(object["voices"], "part.\(id).voices"), rawVoices != 1 {
                throw ModelError.invalid("Answer part '\(id)' is a single line; omit voices or set 1.")
            }
            guard case .string(let source)? = object["source"], !source.isEmpty else {
                throw ModelError.invalid("Answer part '\(id)' needs source, e.g. \"body.top\".")
            }
            let delay = try optionalNumber(object["delayBeats"], "part.\(id).delayBeats") ?? 0
            guard (0...64).contains(delay) else {
                throw ModelError.invalid("Part '\(id)' delayBeats must be 0…64 beats.")
            }
            let motion = object["motion"]?.string ?? "contrary"
            guard motion == "contrary" else {
                throw ModelError.invalid("Part '\(id)' motion supports \"contrary\".")
            }
            let whereGap = object["where"]?.string ?? "gaps"
            guard whereGap == "gaps" || whereGap == "all" else {
                throw ModelError.invalid("Part '\(id)' where must be \"gaps\" or \"all\".")
            }
            let maxLeap = try optionalNumber(object["maxLeap"], "part.\(id).maxLeap") ?? 5
            guard (0.5...24).contains(maxLeap) else {
                throw ModelError.invalid("Part '\(id)' maxLeap must be 0.5…24 semitones.")
            }
            return Part(
                id: id, role: role, voice: voice, play: play, replace: replace, voices: 1, range: range, peak: peak,
                pan: pan, attack: attack, translate: translate, source: source, delayBeats: delay, motion: motion,
                whereGap: whereGap, maxLeap: maxLeap, pitch: nil, pitches: nil, pattern: nil, gate: nil,
                mixFields: mixFields)
        }
        // Roll part.
        let pitch = try optionalNumber(object["pitch"], "part.\(id).pitch")
        let pitches: [Double]? =
            (object["pitches"] == nil || isNull(object["pitches"]))
            ? nil : try numberArray(object["pitches"], "part.\(id).pitches")
        let pattern: [Double]? =
            (object["pattern"] == nil || isNull(object["pattern"]))
            ? nil : try numberArray(object["pattern"], "part.\(id).pattern")
        if let pitches, !(1...64).contains(pitches.count) {
            throw ModelError.invalid("Part '\(id)' pitches needs 1…64 MIDI pitches.")
        }
        if let pattern, !(1...64).contains(pattern.count) {
            throw ModelError.invalid("Part '\(id)' pattern needs 1…64 semitone offsets.")
        }
        guard pitch != nil || pitches != nil || pattern != nil || ContactVoice(rawValue: voice) != nil else {
            throw ModelError.invalid("Roll part '\(id)' needs pitch, pitches or pattern.")
        }
        let gate = try optionalNumber(object["gate"], "part.\(id).gate")
        if let gate, !(0.005...30).contains(gate) {
            throw ModelError.invalid("Part '\(id)' gate must be 0.005…30 seconds.")
        }
        return Part(
            id: id, role: role, voice: voice, play: play, replace: replace, voices: 1, range: range, peak: peak,
            pan: pan, attack: attack, translate: translate, source: nil, delayBeats: 0, motion: "contrary",
            whereGap: "all", maxLeap: 5, pitch: pitch, pitches: pitches, pattern: pattern, gate: gate,
            mixFields: mixFields)
    }

    private static func optionalInteger(_ value: JSONValue?, _ name: String) throws -> Int? {
        guard !isNull(value) else { return nil }
        return try integer(value, name)
    }

    // MARK: - Compilation

    public func compile() throws -> Result {
        try Self.compileParts(id: id, seed: seed, clock: clock, harmony: harmony, parts: parts)
    }

    private static func mod12(_ x: Int) -> Int { ((x % 12) + 12) % 12 }

    private static func noteRow(
        time: Double, pitch: Double, peak: Double, gate: Double, pan: Double, attack: Double?
    ) -> [Double] {
        var row = [time, pitch, peak, gate]
        let hasAttack = attack != nil && attack! > 0
        if pan != 0 || hasAttack { row.append(pan) }
        if hasAttack {
            if row.count < 5 { row.append(0) }
            row.append(attack!)
        }
        return row
    }

    private static func compileParts(
        id: String, seed: Int, clock: Clock, harmony: Harmony?, parts: [Part]
    ) throws -> Result {
        var compiled: [CompiledPart] = []
        let warnings: [String] = []
        var lanes: [String: (top: [VoiceLeading.LaneNote], bass: [VoiceLeading.LaneNote])] = [:]
        if let harmony, let map = clock.tempo {
            guard abs(harmony.totalBeats - map.beats) <= max(0.02, map.beats * 0.001) else {
                throw ModelError.invalid(
                    "Harmony beats (\(Format.number(harmony.totalBeats))) do not match clock beats (\(Format.number(map.beats)))."
                )
            }
            let key = try VoiceLeading.parseKey(harmony.key)
            let chords = try harmony.chords.map { try VoiceLeading.parseChord($0, in: key) }
            // Harmony parts first so answer parts can reference any of them.
            for part in parts where part.play == .harmony {
                let range = try resolvedRange(part, fallback: pitchRange(for: part.voice))
                let voicings = try VoiceLeading.voiceLead(
                    key: key, chords: harmony.chords, beats: harmony.beats, voices: part.voices, range: range,
                    voicing: VoiceLeading.Voicing(rawValue: harmony.voicing) ?? .open,
                    commonTones: harmony.commonTones == "tie" ? .tie : .none)
                let tied = harmony.commonTones == "tie"
                struct Pending {
                    var time: Double
                    var pitch: Double
                    var gate: Double
                }
                var pending: [Pending] = []
                var lanesByVoice: [Int: Int] = [:]
                for voicing in voicings {
                    let start = map.time(forBeat: voicing.startBeat) - map.start
                    let end = map.time(forBeat: voicing.startBeat + voicing.beats) - map.start
                    let gate = max(0.005, end - start)
                    for (laneIndex, pitch) in voicing.notes.enumerated() {
                        if tied, let existing = lanesByVoice[laneIndex], pending[existing].pitch == Double(pitch),
                            abs(pending[existing].time + pending[existing].gate - start) < 1e-4
                        {
                            pending[existing].gate = end - pending[existing].time
                        } else {
                            pending.append(Pending(time: start, pitch: Double(pitch), gate: gate))
                            lanesByVoice[laneIndex] = pending.count - 1
                        }
                    }
                }
                let ordered = pending.sorted {
                    if abs($0.time - $1.time) > 1e-9 { return $0.time < $1.time }
                    return $0.pitch < $1.pitch
                }
                guard ordered.count <= SoundPhrase.maximumNotes else {
                    throw ModelError.invalid(
                        "Part '\(part.id)' expands to \(ordered.count) notes, over the \(SoundPhrase.maximumNotes)-note part limit."
                    )
                }
                let rows = ordered.map {
                    noteRow(
                        time: $0.time, pitch: $0.pitch, peak: part.peak, gate: $0.gate, pan: part.pan,
                        attack: part.attack)
                }
                let phrase = SoundPhrase(
                    voice: part.voice, notes: rows, translate: part.translate, seed: seed)
                let top = VoiceLeading.topLine(voicings, tieCommonTones: tied)
                let bass = VoiceLeading.bassLine(voicings, tieCommonTones: tied)
                lanes[part.id] = (top, bass)
                compiled.append(
                    CompiledPart(
                        id: part.id, role: part.role, voice: part.voice, play: part.play, replace: part.replace,
                        at: clock.from, phrase: phrase, peak: part.peak, range: range,
                        sceneStart: clock.from + (rows.first?.first ?? 0),
                        sceneEnd: clock.from + (rows.map { $0[0] + $0[3] }.max() ?? 0),
                        warnings: [], lane: top, voicings: voicings, extra: part.mixFields))
            }
            // Answer parts in listed order (they may reference harmony or copied answer lanes).
            let chordStarts: [(start: Double, end: Double, tones: [Int])] = {
                var out: [(Double, Double, [Int])] = []
                var cursor = 0.0
                for (index, chord) in chords.enumerated() {
                    out.append((cursor, cursor + harmony.beats[index], chord.tones))
                    cursor += harmony.beats[index]
                }
                return out
            }()
            let scalePCs = Set(key.scale.map { mod12(key.tonic + $0) })
            func allowedPCs(at beat: Double) -> Set<Int> {
                if let match = chordStarts.first(where: { beat >= $0.start - 1e-6 && beat < $0.end - 1e-6 }) {
                    return Set(match.tones)
                }
                return scalePCs
            }
            for part in parts where part.play == .answer {
                guard let source = part.source else {
                    throw ModelError.invalid("Answer part '\(part.id)' needs source.")
                }
                guard let dot = source.lastIndex(of: ".") else {
                    throw ModelError.invalid("Answer source '\(source)' needs part.lane, e.g. \"body.top\".")
                }
                let sourceID = String(source[..<dot])
                let laneName = String(source[source.index(after: dot)...])
                guard let sourceLanes = lanes[sourceID] else {
                    throw ModelError.invalid(
                        "Answer source part '\(sourceID)' not found before '\(part.id)' (or it has no line).")
                }
                let sourceLane: [VoiceLeading.LaneNote]
                switch laneName {
                case "top": sourceLane = sourceLanes.top
                case "bass": sourceLane = sourceLanes.bass
                default:
                    throw ModelError.invalid("Answer source lane must be .top or .bass, not '.\(laneName)'.")
                }
                guard !sourceLane.isEmpty else {
                    throw ModelError.invalid("Answer source '\(source)' has no notes.")
                }
                let fallbackRange = pitchRange(for: part.voice) ?? 48.0...84.0
                let range = try resolvedRange(part, fallback: fallbackRange)
                let low = Int(ceil(range.lowerBound)), high = Int(floor(range.upperBound))
                let totalBeats = map.beats
                let attacks = sourceLane.map(\.startBeat).sorted()
                var candidates: [VoiceLeading.LaneNote] = []
                var partWarnings: [String] = []
                for note in sourceLane {
                    let onset = note.startBeat + part.delayBeats
                    if onset < -1e-6 { continue }
                    if onset >= totalBeats - 1e-6 {
                        partWarnings.append(
                            "answer skipped after beat \(Format.number(onset.rounded(places: 3))): past harmony end"
                        )
                        continue
                    }
                    var duration = note.beats
                    if part.whereGap == "gaps" {
                        if attacks.contains(where: { abs($0 - onset) < 0.05 }) {
                            partWarnings.append(
                                "answer rests at beat \(Format.number(onset.rounded(places: 3))): source attacks there"
                            )
                            continue
                        }
                        let nextAttack = attacks.first(where: { $0 > onset + 1e-6 }) ?? totalBeats
                        duration = min(duration, nextAttack - onset)
                        if duration < 0.2 {
                            partWarnings.append(
                                "answer rests near beat \(Format.number(onset.rounded(places: 3))): no gap before next source attack"
                            )
                            continue
                        }
                    } else {
                        duration = min(duration, totalBeats - onset)
                        if duration < 0.05 { continue }
                    }
                    if candidates.contains(where: { abs($0.startBeat - onset) < 1e-6 }) { continue }
                    candidates.append(
                        VoiceLeading.LaneNote(startBeat: onset, beats: duration, midi: note.midi))
                }
                guard !candidates.isEmpty else {
                    throw ModelError.invalid(
                        "Answer part '\(part.id)' has no gap to answer in '\(source)'; reduce delayBeats or set where:\"all\"."
                    )
                }
                let pivot = Double(low + high) / 2
                var previous: Int?
                var answerNotes: [VoiceLeading.LaneNote] = []
                for candidate in candidates {
                    let allowed = allowedPCs(at: candidate.startBeat)
                    let activeSource = Set(
                        sourceLane.filter {
                            $0.startBeat <= candidate.startBeat + 1e-6
                                && candidate.startBeat < $0.startBeat + $0.beats - 1e-6
                        }.map(\.midi))
                    let raw = 2 * pivot - Double(candidate.midi)
                    var options: [(pitch: Int, cost: Double)] = []
                    for pitch in low...high where allowed.contains(mod12(pitch)) {
                        if activeSource.contains(pitch) { continue }
                        if let previous, Double(abs(pitch - previous)) > part.maxLeap + 1e-9 { continue }
                        let motionCost = previous.map { abs(Double(pitch - $0)) * 0.05 } ?? 0
                        options.append((pitch, abs(Double(pitch) - raw) + motionCost))
                    }
                    guard let best = options.min(by: { ($0.cost, $0.pitch) < ($1.cost, $1.pitch) }) else {
                        throw ModelError.invalid(
                            "Answer '\(part.id)' has no legal pitch at beat \(Format.number(candidate.startBeat.rounded(places: 3))) inside range \(low)…\(high) within maxLeap \(Format.number(part.maxLeap)); widen the range, move the source or raise maxLeap."
                        )
                    }
                    answerNotes.append(
                        VoiceLeading.LaneNote(
                            startBeat: candidate.startBeat, beats: candidate.beats, midi: best.pitch))
                    previous = best.pitch
                }
                let rows = answerNotes.map { note -> [Double] in
                    let start = map.time(forBeat: note.startBeat) - map.start
                    let end = map.time(forBeat: note.startBeat + note.beats) - map.start
                    return noteRow(
                        time: start, pitch: Double(note.midi), peak: part.peak, gate: max(0.01, end - start),
                        pan: part.pan, attack: part.attack)
                }
                guard rows.count <= SoundPhrase.maximumNotes else {
                    throw ModelError.invalid("Part '\(part.id)' exceeds \(SoundPhrase.maximumNotes) notes.")
                }
                let phrase = SoundPhrase(
                    voice: part.voice, notes: rows, translate: part.translate, seed: seed + 17)
                lanes[part.id] = (answerNotes, answerNotes)
                compiled.append(
                    CompiledPart(
                        id: part.id, role: part.role, voice: part.voice, play: part.play, replace: part.replace,
                        at: clock.from, phrase: phrase, peak: part.peak, range: range,
                        sceneStart: clock.from + (rows.first?.first ?? 0),
                        sceneEnd: clock.from + (rows.map { $0[0] + $0[3] }.max() ?? 0),
                        warnings: partWarnings, lane: answerNotes, voicings: [], extra: part.mixFields))
            }
            guard compiled.count == parts.count else {
                let unknown = parts.filter { $0.play != .harmony && $0.play != .answer }.map(\.id)
                throw ModelError.invalid("Unsupported part play for \(unknown.joined(separator: ", ")).")
            }
        } else if let roll = clock.roll {
            for part in parts where part.play == .roll {
                let times = roll.times.map { $0 - clock.from }
                let basePitch = part.pitch ?? (ContactVoice(rawValue: part.voice) == nil ? 60 : 0)
                let playable = pitchRange(for: part.voice)
                var rows: [[Double]] = []
                var lane: [VoiceLeading.LaneNote] = []
                var partWarnings: [String] = []
                for index in 0..<roll.count {
                    let pitch: Double
                    if let pitches = part.pitches {
                        pitch = pitches[index % pitches.count]
                    } else if let pattern = part.pattern {
                        pitch = basePitch + pattern[index % pattern.count]
                    } else {
                        pitch = basePitch
                    }
                    if let playable, !playable.contains(pitch) {
                        throw ModelError.invalid(
                            "Roll part '\(part.id)' event \(index + 1) pitch \(Format.number(pitch)) is outside \(part.voice) range \(Int(playable.lowerBound))…\(Int(playable.upperBound))."
                        )
                    }
                    let gate: Double
                    if let fixed = part.gate {
                        gate = fixed
                    } else {
                        let local = index < times.count - 1 ? times[index + 1] - times[index] : roll.lastSpacing
                        gate = min(0.4, max(0.03, local * 2.2))
                    }
                    rows.append(
                        noteRow(
                            time: times[index], pitch: pitch, peak: part.peak, gate: gate, pan: part.pan,
                            attack: part.attack))
                    lane.append(
                        VoiceLeading.LaneNote(
                            startBeat: Double(index), beats: 1, midi: Int(pitch.rounded())))
                }
                if let pitches = part.pitches, roll.count % pitches.count != 0 {
                    partWarnings.append("pitch cycle (\(pitches.count)) does not divide \(roll.count) events")
                }
                if let pattern = part.pattern, roll.count % pattern.count != 0 {
                    partWarnings.append("pattern cycle (\(pattern.count)) does not divide \(roll.count) events")
                }
                guard rows.count <= SoundPhrase.maximumNotes else {
                    throw ModelError.invalid(
                        "Roll part '\(part.id)' expands to \(rows.count) notes, over the \(SoundPhrase.maximumNotes)-note part limit."
                    )
                }
                let range = part.range ?? playable ?? 0.0...127.0
                let phrase = SoundPhrase(
                    voice: part.voice, notes: rows, translate: part.translate,
                    seed: seed + 31 * (compiled.count + 1))
                compiled.append(
                    CompiledPart(
                        id: part.id, role: part.role, voice: part.voice, play: .roll, replace: part.replace,
                        at: clock.from, phrase: phrase, peak: part.peak, range: range,
                        sceneStart: clock.from + (times.first ?? 0),
                        sceneEnd: clock.from + (times.last ?? 0), warnings: partWarnings, lane: lane, voicings: [],
                        extra: part.mixFields))
            }
            guard compiled.count == parts.count else {
                throw ModelError.invalid("Roll clock parts must use play: roll.")
            }
        } else {
            throw ModelError.invalid("Clock has no tempo map or roll.")
        }
        // Keep original part order.
        let order = Dictionary(uniqueKeysWithValues: parts.enumerated().map { ($1.id, $0) })
        compiled.sort { (order[$0.id] ?? 0) < (order[$1.id] ?? 0) }
        let hash = planHash(id: id, seed: seed, clock: clock, harmony: harmony, parts: compiled)
        return Result(
            id: id, seed: seed, hash: hash, clock: clock, harmony: harmony, parts: compiled, warnings: warnings)
    }

    private static func pitchRange(for voice: String) -> ClosedRange<Double>? {
        if ContactVoice(rawValue: voice) != nil { return -1...1 }
        return SoundPhrase.SynthVoice(rawValue: voice)?.pitchRange ?? PlayedInstrument(rawValue: voice)?.pitchRange
    }

    private static func resolvedRange(_ part: Part, fallback: ClosedRange<Double>?) throws -> ClosedRange<Double> {
        if let range = part.range {
            if let instrument = PlayedInstrument(rawValue: part.voice),
                !instrument.pitchRange.contains(range.lowerBound) || !instrument.pitchRange.contains(range.upperBound)
            {
                throw ModelError.invalid("Part '\(part.id)' exceeds the playable range of \(part.voice).")
            }
            guard range.upperBound - range.lowerBound >= 1 else {
                throw ModelError.invalid("Part '\(part.id)' range must span at least one semitone.")
            }
            return range
        }
        guard let fallback else {
            throw ModelError.invalid("Part '\(part.id)' needs a range [low, high] for voice-leading.")
        }
        return fallback
    }

    private static func planHash(
        id: String, seed: Int, clock: Clock, harmony: Harmony?, parts: [CompiledPart]
    ) -> String {
        var h: UInt64 = 0xCBF2_9CE4_8422_2325
        func mixInt(_ value: Int) {
            h ^= UInt64(bitPattern: Int64(value))
            h = h &* 0x0000_0100_0000_01B3
            h ^= h >> 29
        }
        func mixString(_ text: String) {
            for byte in text.utf8 { mixInt(Int(byte)) }
            mixInt(-1)
        }
        mixString(id)
        mixInt(seed)
        mixString(clock.shape)
        mixInt(Int((clock.from * 1000).rounded()))
        mixInt(Int((clock.to * 1000).rounded()))
        for bpm in clock.bpm { mixInt(Int((bpm * 100).rounded())) }
        if let roll = clock.roll {
            mixInt(roll.count)
            mixInt(Int((roll.firstSpacing * 10000).rounded()))
            mixInt(Int((roll.lastSpacing * 10000).rounded()))
        }
        if let harmony {
            mixString(harmony.key)
            mixString(harmony.voicing)
            mixString(harmony.commonTones)
            for (index, chord) in harmony.chords.enumerated() {
                mixString(chord)
                mixInt(Int((harmony.beats[index] * 1000).rounded()))
            }
        }
        for part in parts {
            mixString(part.id)
            mixString(part.voice)
            mixInt(Int((part.at * 1000).rounded()))
            for row in part.phrase.notes {
                for value in row { mixInt(Int((value * 1000).rounded())) }
                mixInt(-2)
            }
        }
        return String(format: "%016llx", h)
    }
}
