import ArclightCore
import ArclightPrompts
import Foundation

extension MCPServer {
    static let performanceFields: [String: JSONValue] = [
        "voice": prop(
            "string",
            "MIDI: bass, bassoon, bell, bloom, breath, bubble, cello, clarinet, flute, harp, keys, marimba, piano, pizz, pluck, pulse. Relative semitones: thud, snap, wood, log, kick, snare, shaker or a local foley- id"
        ),
        "bpm": prop("number", "If set, note times and gates are beats. at stays in seconds."),
        "notes": prop(
            "array",
            "[time from at, MIDI pitch or relative semitones for percussion/Foley/sample, peak dBFS −60…−1, gate (0 natural), pan]. Last two optional. Up to \(SoundPhrase.maximumNotes). Simultaneous notes form chords.",
            extra: [
                "minItems": 1, "maxItems": .number(Double(SoundPhrase.maximumNotes)),
                "items": ["type": "array", "minItems": 3, "maxItems": 5, "items": ["type": "number"]],
            ]),
    ]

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
                if let saved = old?.phrase, part["notes"] == nil {
                    guard case .string(let voice) = part["voice"], part["sample"] == nil,
                        part["slice"] == nil, part["bpm"] == nil
                    else {
                        throw ToolError("To change instrumentation give voice only, otherwise supply the full notes.")
                    }
                    phrase = SoundPhrase(voice: voice, bpm: saved.bpm, notes: saved.notes)
                } else {
                    guard part["notes"] != nil else { throw ToolError("A new part needs notes.") }
                    phrase = try value.decoded(as: SoundPhrase.self)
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
                let audio = try phrase.render(resolvedSample: source, available: scene.duration - offset)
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
                (["\(scene.id) rev \(saved.rev)"] + result + ["Check mix_check with picture and audition if available."])
                    .joined(separator: "\n"))
        }
    }
}
