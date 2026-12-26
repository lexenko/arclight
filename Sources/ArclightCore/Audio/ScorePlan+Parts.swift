import Foundation

extension ScorePlan {
    private static let passthroughKeys: Set<String> = [
        "gain", "fadeIn", "fadeOut", "reverb", "space", "duck", "eq", "width", "minimumIntensity", "follow",
    ]

    static func parsePart(_ value: JSONValue, index: Int, clock: Clock, harmony: Harmony?) throws -> Part {
        guard let object = value.object else { throw ModelError.invalid("part \(index + 1) needs an object.") }
        guard case .string(let id)? = object["id"], !id.isEmpty, id.count <= 90 else {
            throw ModelError.invalid("Each part needs a unique id (1…90 characters).")
        }
        guard case .string(let voice)? = object["voice"], !voice.isEmpty else {
            throw ModelError.invalid("Part '\(id)' needs a voice.")
        }
        let fields = SoundFields(object, path: "part.\(id)")
        let play = try playMode(fields["play"]?.string, id: id, voice: voice, clock: clock, harmony: harmony)
        let role = fields["role"]?.string ?? "music"
        let replace = try fields.optionalBool("replace") ?? false
        let translate = fields["translate"]?.string
        if let translate, translate != "small" {
            throw ModelError.invalid("Part '\(id)' translate supports only \"small\".")
        }
        var range: ClosedRange<Double>?
        if fields["range"] != nil {
            let pair = try fields.numbers("range")
            guard pair.count == 2, pair[0] < pair[1], pair[0] >= 0, pair[1] <= 127 else {
                throw ModelError.invalid("Part '\(id)' range needs [low, high] MIDI notes inside 0…127.")
            }
            range = pair[0]...pair[1]
        }
        let peak = try fields.optionalNumber("peak") ?? (play == .roll ? -15 : -16)
        guard (-60 ... -1).contains(peak) else { throw ModelError.invalid("Part '\(id)' peak must be −60…−1 dBFS.") }
        let pan = try fields.optionalNumber("pan") ?? 0
        guard (-1...1).contains(pan) else { throw ModelError.invalid("Part '\(id)' pan must be −1…1.") }
        let attack = try fields.optionalNumber("attack")
        if let attack, !(0...30).contains(attack) {
            throw ModelError.invalid("Part '\(id)' attack must be 0…30 seconds.")
        }
        let options = try partOptions(play, fields: fields, id: id, voice: voice, range: range)
        return Part(
            id: id, role: role, voice: voice, play: play, replace: replace, voices: options.voices, range: range,
            peak: peak, pan: pan, attack: attack, translate: translate, source: options.source,
            delayBeats: options.delay, motion: "contrary", whereGap: options.whereGap, maxLeap: options.maxLeap,
            pitch: options.pitch, pitches: options.pitches, pattern: options.pattern, gate: options.gate,
            mixFields: object.filter { passthroughKeys.contains($0.key) && $0.value != .null })
    }

    private static func playMode(
        _ raw: String?, id: String, voice: String, clock: Clock, harmony: Harmony?
    ) throws -> Play {
        let play: Play
        if let raw {
            guard let mode = Play(rawValue: raw) else {
                throw ModelError.invalid("Part '\(id)' play must be harmony, answer or roll.")
            }
            play = mode
        } else if clock.roll != nil {
            play = .roll
        } else if harmony != nil {
            play = .harmony
        } else {
            throw ModelError.invalid(
                "Part '\(id)' needs play: harmony or answer with harmony, or use a roll clock for play: roll.")
        }
        if clock.roll != nil {
            guard play == .roll else {
                throw ModelError.invalid("Roll clock parts use play: roll (part '\(id)').")
            }
            guard harmony == nil else { throw ModelError.invalid("Roll clock cannot be combined with harmony.") }
        } else {
            guard play != .roll else {
                throw ModelError.invalid("play: roll needs clock.shape \"roll\" (part '\(id)').")
            }
            if ContactVoice(rawValue: voice) != nil {
                throw ModelError.invalid("Use \(voice) for contacts with a roll clock and a pitch of zero.")
            }
            guard harmony != nil else {
                throw ModelError.invalid("Parts playing \(play.rawValue) need harmony (part '\(id)').")
            }
        }
        return play
    }

    private struct PartOptions {
        var voices = 1
        var source: String?
        var delay = 0.0
        var whereGap = "all"
        var maxLeap = 5.0
        var pitch: Double?
        var pitches: [Double]?
        var pattern: [Double]?
        var gate: Double?
    }

    private static func partOptions(
        _ play: Play, fields: SoundFields, id: String, voice: String, range: ClosedRange<Double>?
    ) throws -> PartOptions {
        switch play {
        case .harmony:
            let voices = try fields.optionalInteger("voices") ?? 3
            guard (2...6).contains(voices) else {
                throw ModelError.invalid("Part '\(id)' voices must be 2…6 for harmony.")
            }
            if voices != 3, let range, range.upperBound - range.lowerBound < Double(voices - 1) {
                throw ModelError.invalid("Part '\(id)' range is too narrow for \(voices) voices.")
            }
            return PartOptions(voices: voices)
        case .answer:
            if let voices = try fields.optionalInteger("voices"), voices != 1 {
                throw ModelError.invalid("Answer part '\(id)' is a single line; omit voices or set 1.")
            }
            guard case .string(let source)? = fields["source"], !source.isEmpty else {
                throw ModelError.invalid("Answer part '\(id)' needs source, e.g. \"body.top\".")
            }
            let delay = try fields.optionalNumber("delayBeats") ?? 0
            guard (0...64).contains(delay) else {
                throw ModelError.invalid("Part '\(id)' delayBeats must be 0…64 beats.")
            }
            if let motion = fields["motion"]?.string, motion != "contrary" {
                throw ModelError.invalid("Part '\(id)' motion supports \"contrary\".")
            }
            let whereGap = fields["where"]?.string ?? "gaps"
            guard whereGap == "gaps" || whereGap == "all" else {
                throw ModelError.invalid("Part '\(id)' where must be \"gaps\" or \"all\".")
            }
            let maxLeap = try fields.optionalNumber("maxLeap") ?? 5
            guard (0.5...24).contains(maxLeap) else {
                throw ModelError.invalid("Part '\(id)' maxLeap must be 0.5…24 semitones.")
            }
            return PartOptions(source: source, delay: delay, whereGap: whereGap, maxLeap: maxLeap)
        case .roll:
            let pitch = try fields.optionalNumber("pitch")
            let pitches = fields["pitches"] == nil ? nil : try fields.numbers("pitches")
            let pattern = fields["pattern"] == nil ? nil : try fields.numbers("pattern")
            if let pitches, !(1...64).contains(pitches.count) {
                throw ModelError.invalid("Part '\(id)' pitches needs 1…64 MIDI pitches.")
            }
            if let pattern, !(1...64).contains(pattern.count) {
                throw ModelError.invalid("Part '\(id)' pattern needs 1…64 semitone offsets.")
            }
            guard pitch != nil || pitches != nil || pattern != nil || ContactVoice(rawValue: voice) != nil else {
                throw ModelError.invalid("Roll part '\(id)' needs pitch, pitches or pattern.")
            }
            let gate = try fields.optionalNumber("gate")
            if let gate, !(0.005...30).contains(gate) {
                throw ModelError.invalid("Part '\(id)' gate must be 0.005…30 seconds.")
            }
            return PartOptions(pitch: pitch, pitches: pitches, pattern: pattern, gate: gate)
        }
    }
}
