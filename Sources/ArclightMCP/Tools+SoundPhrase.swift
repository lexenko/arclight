import ArclightCore
import ArclightPrompts
import Foundation

extension MCPServer {
    private static let recordedRanges = Dictionary(grouping: InstrumentTake.all, by: \.voice)
        .compactMap { voice, takes -> String? in
            let roots = takes.map(\.midi)
            guard let low = roots.min(), let high = roots.max(), high > 0 else { return nil }
            return "\(voice) \(Format.number(low))…\(Format.number(high))"
        }.sorted().joined(separator: ", ")

    static let performanceFields: [String: JSONValue] = [
        "voice": prop(
            "string",
            "Sustained MIDI (arbitrary gate): strings, brass, drone, organ, choir, felt. Recorded MIDI roots (stay within ±24 semitones of a root): \(recordedRanges). Relative semitones: thud, snap, wood, log, kick, snare, shaker or a local foley- or motion- id"
        ),
        "bpm": prop("number", "If set, note times, gates, attacks and dynamics times are beats. at stays in seconds."),
        "dynamics": prop(
            "array",
            "Optional phrase-wide expression curve: 2–48 [time, level 0…2] pairs for crescendos, swells or sudden drops to silence. Works on notes and texture (texture times are seconds).",
            extra: ["items": ["type": "array", "minItems": 2, "maxItems": 2, "items": ["type": "number"]]]),
        "effort": prop(
            "number",
            "Optional 0…1 effort override for sustained voices. Otherwise peak dBFS maps onto effort and shapes harmonic brightness, bow air and hammer attack."
        ),
        "glideMs": prop("number", "Optional smooth pitch glide from the connected previous note, 0…2000 ms."),
        "legato": prop("boolean", "Treat small gaps as connected and default glide to 55 ms."),
        "translate": prop("string", "Optional small-speaker warmth lane.", extra: ["enum": ["small"]]),
        "seed": prop("integer", "Deterministic phrase seed for sustained-voice and recorded-take selection."),
        "texture": schema(
            [
                "grain": prop("number", "Seconds per fragment, 0.006–0.18"),
                "density": prop("number", "Fragments per second at full pressure, 12–400. grain × density ≤10"),
                "peak": prop("number", "Peak dBFS −60…−1"),
                "curve": prop(
                    "array",
                    "Instead of notes and bpm. Continuous motion from a foley- or motion- voice or sample slice. 2–48 [seconds from 0, pressure 0–1, optional semitones −24…12, optional pan ±1] up to 30s.",
                    extra: ["items": ["type": "array", "items": ["type": "number"]]]),
            ], required: ["grain", "density", "peak", "curve"]),
        "notes": prop(
            "array",
            "[time from at, MIDI pitch or relative semitones for percussion/Foley/sample, peak dBFS −60…−1, gate (0 natural), pan, attack (swell s/beats)]. Last three optional. Up to \(SoundPhrase.maximumNotes). Simultaneous notes form chords.",
            extra: [
                "minItems": 1, "maxItems": .number(Double(SoundPhrase.maximumNotes)),
                "items": ["type": "array", "minItems": 3, "maxItems": 6, "items": ["type": "number"]],
            ]),
    ]

    static func performance(_ fields: [String: JSONValue]) throws -> SoundPhrase {
        var score = fields
        if score["texture"] != nil {
            guard score["notes"] == nil else { throw ToolError("Use either notes or texture.") }
            score["notes"] = .array([])
        }
        guard score["notes"] != nil else { throw ToolError("Supply notes or texture.") }
        // Some clients pad optional gate, pan and attack columns with null. Their defaults are zero.
        if let notes = fields["notes"]?.array {
            score["notes"] = .array(
                notes.map { note in
                    guard var row = note.array, (4...6).contains(row.count) else { return note }
                    for i in 3..<row.count where row[i] == .null { row[i] = 0 }
                    return .array(row)
                })
        }
        return try JSONValue.object(score).decoded(as: SoundPhrase.self)
    }

    func soundPhraseTool() -> Tool {
        let fields = Self.placeProps.filter { Self.placeFields.contains($0.key) || ["id", "at"].contains($0.key) }
        let part = schema(
            fields.merging(Self.performanceFields) { _, new in new }.merging([
                "sample": prop("string", "Instead of voice, play an existing audio asset with slice"),
                "slice": prop(
                    "array", "[start, contact, end] in source seconds, up to 8s", extra: ["items": ["type": "number"]]),
                "replace": prop(
                    "boolean",
                    "Rewrite a phrase by id. To change only the instrument supply voice and omit notes. This keeps its notes and tempo."
                ),
            ]) { _, new in new }, required: ["id"])
        return Tool(
            name: "sound_phrase",
            description:
                "Play an original rhythm, motif or sound gesture with real recorded instruments, Foley or sampled audio. Offline. One editable sound per part in one scene revision. guide(sound) for ranges.",
            schema: schema(
                [
                    "scene": prop("string"),
                    "parts": prop("array", "1…12 parts, each up to 60s", extra: ["items": part]),
                ], required: ["scene", "parts"])
        ) { [unowned self] a in
            let s = try requireStore()
            let scene = try s.scene(a.str("scene"))
            guard let parts = a["parts"]?.array, (1...12).contains(parts.count) else {
                throw ToolError("Supply 1…12 parts.")
            }
            var next = scene
            var ids = Set<String>()
            var pending: [(String, Stereo)] = []
            var count = 0
            for value in parts {
                guard let part = value.object, case .string(let id) = part["id"], !id.isEmpty, id.count <= 90,
                    ids.insert(id).inserted
                else { throw ToolError("Each part needs a unique id.") }
                let old = scene.sound(id)
                guard old == nil ? part["replace"]?.bool != true : old?.phrase != nil && part["replace"] == .bool(true)
                else {
                    throw ToolError("Choose a fresh id or set replace:true for an existing phrase (\(id)).")
                }
                let phrase: SoundPhrase
                if let saved = old?.phrase, part["notes"] == nil, part["texture"] == nil {
                    guard case .string(let voice) = part["voice"], part["sample"] == nil,
                        part["slice"] == nil, part["bpm"] == nil
                    else {
                        throw ToolError("To change instrumentation give voice only, otherwise supply the full notes.")
                    }
                    phrase = SoundPhrase(
                        voice: voice, bpm: saved.bpm, notes: saved.notes, texture: saved.texture,
                        dynamics: saved.dynamics, effort: saved.effort, glideMs: saved.glideMs,
                        legato: saved.legato, translate: saved.translate, seed: saved.seed)
                } else {
                    phrase = try Self.performance(part)
                }
                var op = part.filter { Self.placeFields.contains($0.key) }
                op["op"] = "sound"
                op["id"] = .string(id)
                op["src"] = "pending.wav"
                if let at = part["at"] {
                    guard case .number(let t) = at, t.isFinite, t >= 0, t < scene.duration else {
                        throw ToolError("at must be inside the scene.")
                    }
                    op["offset"] = at
                }
                if old == nil && op["role"] == nil { op["role"] = "sfx" }
                next = try SceneOps.apply([.object(op)], to: next).scene
                guard let index = next.sounds?.firstIndex(where: { $0.id == id }) else {
                    throw ToolError("Invalid clip id.")
                }
                next.sounds?[index].phrase = phrase
                let offset = next.sounds?[index].offset ?? 0
                let source = try phrase.sample.map { try AudioReviewPreparer.assetURL($0, store: s) }
                let audio: Stereo
                do {
                    audio = try phrase.render(resolvedSample: source, available: scene.duration - offset)
                } catch let error as ModelError {
                    throw ToolError("Part '\(id)': \(error)")
                }
                count += audio.count
                guard count <= 180 * Int(Stereo.rate) else {
                    throw ToolError("Split this score into smaller calls (180s total stem duration per call).")
                }
                pending.append((id, audio))
            }
            try validate(next)
            var result = [String]()
            for (id, audio) in pending {
                guard let index = next.sounds?.firstIndex(where: { $0.id == id }) else {
                    throw ToolError("Missing part id.")
                }
                let name = try SoundPhrase.printAsset(audio, id: id, store: s)
                next.sounds?[index].src = name
                result.append("\(id) = \(name) · \(Format.number(audio.duration.rounded(places:3)))s")
            }
            let saved = try saveValidated(
                next, store: s, expectedRev: scene.rev, summary: "score \(parts.count) sound parts")
            return text(
                (["\(scene.id) rev \(saved.rev)"] + result + [
                    "Check mix_check with picture. If audio_listen is available and permitted, hear these parts via scope mix after the last edit. Foley solo excludes them."
                ])
                .joined(separator: "\n"))
        }
    }
}
