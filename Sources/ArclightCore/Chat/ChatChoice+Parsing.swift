import Foundation

extension ChatChoice {
    public static func parse(id: String, input: [String: JSONValue]) throws -> ChatChoice {
        guard let s = input["stage"]?.string, let stage = Stage(rawValue: s) else {
            throw ChatChoiceError("stage must be one of world, brief, look, storyboard, motion, sound")
        }
        guard let q = input["question"]?.string?.trimmingCharacters(in: .whitespacesAndNewlines), !q.isEmpty else {
            throw ChatChoiceError("question is required")
        }
        if stage == .world, let body = input["body"]?.string,
            !body.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        {
            throw ChatChoiceError("world pitches must not include body prose")
        }
        var options: [Option] = []
        var ids = Set<String>()
        for (i, o) in (input["options"]?.array ?? []).enumerated() {
            guard let title = o["title"]?.string, !title.isEmpty else {
                throw ChatChoiceError("option \(i): title is required")
            }
            let oid = o["id"]?.string.flatMap { $0.isEmpty ? nil : $0 } ?? String(UnicodeScalar(UInt8(65 + i % 26)))
            if !ids.insert(oid).inserted { throw ChatChoiceError("option ids must differ ('\(oid)')") }
            let visual = try parseVisual(o["visual"], id: oid, stage: stage)
            let sound = try parseSound(o["sound"], id: oid)
            let rawTags = o["tags"]?.array?.compactMap { $0.string?.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }
            var note = o["note"]?.string
            if stage == .world {
                note = note?.trimmingCharacters(in: .whitespacesAndNewlines)
                try validateWorld(id: oid, tags: rawTags, note: note ?? "", visual: visual, sound: sound)
            }
            let tags = rawTags.flatMap { $0.isEmpty ? nil : Array($0.prefix(5)) }
            options.append(
                Option(id: oid, title: title, note: note, tags: tags, visual: visual, sound: sound))
        }
        try validateOptions(options, stage: stage)
        return ChatChoice(
            id: id, stage: stage, question: q, body: input["body"]?.string, options: options,
            multiple: input["multiple"]?.bool ?? false)
    }

    private static func parseVisual(_ value: JSONValue?, id: String, stage: Stage) throws -> Visual? {
        guard let value else { return nil }
        guard let v = value.object else { throw ChatChoiceError("option \(id): invalid visual") }
        guard let scene = v["scene"]?.string, !scene.isEmpty else {
            throw ChatChoiceError("option \(id): visual needs a scene")
        }
        let hasExplicitTimes = v["times"] != nil || v["time"] != nil
        let frames = v["times"].map { $0.array ?? [] } ?? [v["time"] ?? 0]
        let times = frames.compactMap(\.double)
        guard !times.isEmpty, times.count == frames.count, times.allSatisfy({ $0.isFinite && $0 >= 0 }) else {
            throw ChatChoiceError("option \(id): provide one or more nonnegative times in seconds")
        }
        let loop = v["loop"]?.bool ?? (stage == .motion && !hasExplicitTimes)
        guard times.count <= 8 else { throw ChatChoiceError("option \(id): supply at most 8 times per strip") }
        if stage == .look && loop {
            guard times.count == 3, times[0] < times[1], times[1] < times[2] else {
                throw ChatChoiceError(
                    "option \(id): for a moving Look supply three increasing times for setup, action and result"
                )
            }
        }
        return Visual(scene: scene, times: times, loop: loop)
    }

    private static func parseSound(_ value: JSONValue?, id: String) throws -> Sound? {
        guard var so = value?.object else { return nil }
        guard let src = so["src"]?.string, !src.isEmpty else {
            throw ChatChoiceError("option \(id): sound needs src (a file in assets/)")
        }
        let scene = so["scene"]?.string
        let replace = so["replace"]?.array?.compactMap(\.string)
        if let at = so["at"] { so["offset"] = at }
        for k in ["scene", "replace", "at"] { so[k] = nil }
        guard let clip = try? JSONValue.object(so).decoded(as: AudioRef.self) else {
            throw ChatChoiceError("option \(id): sound fields must be numbers (gain, pitch, lowpass…)")
        }
        return Sound(clip: clip, scene: scene, replace: replace)
    }

    private static func validateWorld(
        id: String, tags: [String]?, note: String, visual: Visual?, sound: Sound?
    ) throws {
        guard let tags, (2...4).contains(tags.count) else {
            throw ChatChoiceError("option \(id): world pitches require 2–4 concise feel tags")
        }
        guard !note.isEmpty, note.count <= 180, !note.contains("\n"),
            !note.contains("\r")
        else {
            throw ChatChoiceError(
                "option \(id): world pitches require one single-line note (<= 180 chars, no newlines)")
        }
        guard let visual else {
            throw ChatChoiceError("option \(id): world pitches require a still mood strip visual")
        }
        guard !visual.loop else {
            throw ChatChoiceError("option \(id): world pitches use still mood strips (loop: false), not loops")
        }
        guard (1...3).contains(visual.times.count),
            zip(visual.times, visual.times.dropFirst()).allSatisfy(<)
        else {
            throw ChatChoiceError("option \(id): world visual requires 1–3 increasing times in seconds")
        }
        guard let sound else {
            throw ChatChoiceError("option \(id): world pitches require a sound motif (src in assets/)")
        }
        let src = sound.clip.src.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !src.isEmpty, !src.hasPrefix("/"), !src.hasPrefix("."), !src.contains(".."),
            !src.contains("://")
        else {
            throw ChatChoiceError("option \(id): world sound src must be a relative file in assets/")
        }
    }

    private static func validateOptions(_ options: [Option], stage: Stage) throws {
        if stage == .world, !(2...3).contains(options.count) {
            throw ChatChoiceError("world pitches require 2 or 3 distinct options")
        }
        if stage == .storyboard, options.isEmpty || options.contains(where: { $0.visual?.loop != false }) {
            throw ChatChoiceError("each storyboard needs a visual with still times")
        }
        if stage == .look, options.contains(where: { $0.visual?.loop == true }) {
            guard options.allSatisfy({ $0.visual != nil }),
                options.compactMap(\.visual).reduce(0, { $0 + $1.times.count }) <= ContactSheet.maxFrames
            else {
                throw ChatChoiceError(
                    "moving Looks need a visual per option and at most \(ContactSheet.maxFrames) review frames in total"
                )
            }
        }
        if stage == .sound, !options.isEmpty, options.contains(where: { $0.sound == nil }) {
            throw ChatChoiceError("at the sound stage every option needs a sound to play")
        }
        if options.count > 6 { throw ChatChoiceError("at most 6 options") }
    }
}
