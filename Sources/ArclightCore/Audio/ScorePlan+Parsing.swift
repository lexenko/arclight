import Foundation

extension ScorePlan {
    public init(json: JSONValue) throws {
        guard let object = json.object else { throw ModelError.invalid("sound_score needs an object request.") }
        let root = SoundFields(object)
        if let raw = root["id"] {
            guard case .string(let value) = raw, !value.isEmpty, value.count <= 90 else {
                throw ModelError.invalid("id needs 1…90 characters.")
            }
            id = value
        } else {
            id = "score"
        }
        seed = try root.optionalInteger("seed") ?? 1
        guard let clockObject = root["clock"]?.object else {
            throw ModelError.invalid("sound_score needs clock {from, to/beats, shape, bpm or roll}.")
        }
        clock = try Self.parseClock(SoundFields(clockObject, path: "clock"))
        harmony = try root["harmony"].map(Self.parseHarmony)
        guard let partValues = root["parts"]?.array, (1...12).contains(partValues.count) else {
            throw ModelError.invalid("sound_score needs 1…12 parts.")
        }
        var parsed: [Part] = []
        var seen = Set<String>()
        for (index, value) in partValues.enumerated() {
            let part = try Self.parsePart(value, index: index, clock: clock, harmony: harmony)
            guard seen.insert(part.id).inserted else {
                throw ModelError.invalid("Duplicate part id '\(part.id)'.")
            }
            parsed.append(part)
        }
        parts = parsed
    }

    private static func parseClock(_ fields: SoundFields) throws -> Clock {
        let from = try fields.optionalNumber("from") ?? 0
        guard from >= 0 else { throw ModelError.invalid("clock.from must be at or after scene 0.") }
        let shape: TempoMap.Shape
        switch fields["shape"]?.string?.lowercased() ?? "constant" {
        case "roll": return try parseRollClock(fields, from: from)
        case "linearbpm": shape = .linearBPM
        case "constant" where fields["bpm"]?.array?.count != 2: shape = .constant
        default: throw ModelError.invalid("clock.shape must be constant, linearBPM or roll.")
        }
        let bpm: [Double]
        if fields["bpm"]?.array != nil {
            bpm = try fields.numbers("bpm")
        } else if let single = try fields.optionalNumber("bpm") {
            bpm = [single]
        } else {
            throw ModelError.invalid("clock needs bpm.")
        }
        let map = try TempoMap(
            start: from, end: fields.optionalNumber("to"), beats: fields.optionalNumber("beats"), shape: shape, bpm: bpm
        )
        return Clock(
            shape: shape.rawValue, from: from, to: map.end, beats: map.beats,
            bpm: map.startBPM == map.endBPM ? [map.startBPM] : [map.startBPM, map.endBPM], tempo: map, roll: nil)
    }

    private static func parseRollClock(_ fields: SoundFields, from: Double) throws -> Clock {
        let to = try fields.optionalNumber("to")
        let duration = try fields.optionalNumber("duration")
        if let to, let duration, abs((to - from) - duration) > max(0.002, duration * 0.005) {
            throw ModelError.invalid("Roll clock has conflicting to and duration.")
        }
        guard let end = to ?? duration.map({ from + $0 }) else {
            throw ModelError.invalid("Roll clock needs to or duration.")
        }
        guard end > from else { throw ModelError.invalid("Roll clock needs to after from.") }
        let count = try fields.integer("count")
        guard (2...512).contains(count) else { throw ModelError.invalid("Roll clock count needs 2…512 events.") }
        let spacing: [Double]
        if let pair = fields["spacing"]?.array {
            guard pair.count == 2 else {
                throw ModelError.invalid("clock.spacing needs [first, last] seconds.")
            }
            spacing = try fields.numbers("spacing")
        } else if let single = try fields.optionalNumber("spacing") {
            spacing = [single]
        } else {
            spacing = []
        }
        let first = try fields.optionalNumber("firstSpacing") ?? spacing.first
        let last = try fields.optionalNumber("lastSpacing") ?? spacing.last
        guard let first, let last else {
            throw ModelError.invalid("Roll clock needs spacing [first, last] or firstSpacing/lastSpacing.")
        }
        let roll = try TempoMap.Roll(start: from, end: end, count: count, firstSpacing: first, lastSpacing: last)
        return Clock(shape: "roll", from: from, to: end, beats: nil, bpm: [], tempo: nil, roll: roll)
    }

    private static func parseHarmony(_ value: JSONValue) throws -> Harmony {
        guard let object = value.object else { throw ModelError.invalid("harmony needs an object.") }
        let fields = SoundFields(object, path: "harmony")
        guard case .string(let key)? = fields["key"], !key.isEmpty else {
            throw ModelError.invalid("harmony.key needs a key name such as \"D minor\".")
        }
        let parsedKey = try VoiceLeading.parseKey(key)
        guard let chordValues = fields["chords"]?.array, (1...64).contains(chordValues.count) else {
            throw ModelError.invalid("harmony.chords needs 1…64 chord symbols.")
        }
        let chords: [String] = try chordValues.enumerated().map { index, item in
            guard case .string(let symbol) = item, !symbol.isEmpty else {
                throw ModelError.invalid("harmony.chords[\(index)] needs a chord symbol.")
            }
            return symbol
        }
        let beats = try fields.numbers("beats")
        guard beats.count == chords.count else {
            throw ModelError.invalid("harmony.beats needs one length per chord (\(chords.count)).")
        }
        guard beats.allSatisfy({ $0 > 0 }) else { throw ModelError.invalid("harmony.beats must be positive.") }
        guard let style = VoiceLeading.Voicing(rawValue: fields["voicing"]?.string ?? "open") else {
            throw ModelError.invalid("harmony.voicing must be \"open\" or \"close\".")
        }
        let ties: VoiceLeading.CommonTones
        switch fields["commonTones"] {
        case nil, .bool(true), .string("tie"): ties = .tie
        case .bool(false), .string("none"), .string("rearticulate"): ties = .none
        default: throw ModelError.invalid("harmony.commonTones must be \"tie\" or \"none\".")
        }
        let parsed = try chords.map { try VoiceLeading.parseChord($0, in: parsedKey) }
        return Harmony(
            key: key, chords: chords, beats: beats, style: style, ties: ties, parsedKey: parsedKey, parsedChords: parsed
        )
    }
}
