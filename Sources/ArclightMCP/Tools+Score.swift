import ArclightCore
import ArclightPrompts
import Foundation

extension MCPServer {
    func soundScoreTool() -> Tool {
        let clock = schema(
            [
                "from": prop("number", "Scene second of beat 0"),
                "to": prop("number", "Scene second of the end (non-roll) or last roll event"),
                "duration": prop("number", "Roll alternative to to"),
                "beats": prop("number", "Total beat span (non-roll)"),
                "shape": prop(
                    "string", "constant, linearBPM (accelerando/ritardando) or roll",
                    extra: ["enum": ["constant", "linearBPM", "roll"]]),
                "bpm": prop(
                    "array", "One BPM for constant; [startBPM, endBPM] for linearBPM",
                    extra: ["items": ["type": "number"]]),
                "count": prop("integer", "Roll: number of events 2…512"),
                "spacing": prop(
                    "array", "Roll: [first, last] event spacing in seconds",
                    extra: ["items": ["type": "number"]]),
                "firstSpacing": prop("number", "Roll first spacing seconds"),
                "lastSpacing": prop("number", "Roll last spacing seconds"),
            ], required: ["shape"])
        let harmony = schema(
            [
                "key": prop("string", "e.g. D minor"),
                "chords": prop(
                    "array", "Named or roman chords, e.g. i(add9), VImaj7, iv6, Vsus4",
                    extra: ["items": ["type": "string"]]),
                "beats": prop(
                    "array", "Beat length per chord",
                    extra: ["items": ["type": "number"]]),
                "voicing": prop("string", nil, extra: ["enum": ["open", "close"]]),
                "commonTones": prop("string", nil, extra: ["enum": ["tie", "none"]]),
            ], required: ["key", "chords", "beats"])
        let part = schema(
            [
                "id": prop("string"), "role": prop("string", "Default music"), "voice": prop("string"),
                "play": prop("string", nil, extra: ["enum": ["harmony", "answer", "roll"]]),
                "voices": prop("integer", "Harmony voices 2…6"),
                "range": prop(
                    "array", "[low, high] MIDI range",
                    extra: ["items": ["type": "number"]]),
                "peak": prop("number", "−60…−1 dBFS"),
                "pan": prop("number", "−1…1"),
                "attack": prop("number", "Optional swell seconds"),
                "translate": prop("string", nil, extra: ["enum": ["small"]]),
                "source": prop("string", "Answer source: part.top or part.bass"),
                "delayBeats": prop("number", "Answer delay in beats"),
                "motion": prop("string", nil, extra: ["enum": ["contrary"]]),
                "where": prop("string", nil, extra: ["enum": ["gaps", "all"]]),
                "maxLeap": prop("number", "Answer max leap semitones"),
                "pitch": prop("number", "Roll pitch (MIDI, or base for pattern)"),
                "pitches": prop(
                    "array", "Roll pitches to cycle",
                    extra: ["items": ["type": "number"]]),
                "pattern": prop(
                    "array", "Roll semitone offsets from pitch to cycle",
                    extra: ["items": ["type": "number"]]),
                "gate": prop("number", "Roll fixed gate seconds"),
                "replace": prop("boolean", "Replace an existing phrase with the same id"),
                "gain": prop("number"), "fadeIn": prop("number"), "fadeOut": prop("number"),
                "reverb": prop("number"), "space": prop("string"), "duck": prop("number"),
                "eq": prop("array", nil, extra: ["items": ["type": "number"]]),
                "width": prop("number"), "minimumIntensity": prop("string"), "follow": prop("string"),
            ], required: ["id", "voice"])
        return Tool(
            name: "sound_score",
            description:
                "Compile a musical plan into ordinary editable SoundPhrase WAV parts: constant or linearBPM tempo curves, named chord voice-leading (open/close, tied common tones), a contrary answer line, or a counted accelerating roll. preview inspects timings/warnings without writing; commit writes all parts atomically in one revision.",
            schema: schema(
                [
                    "scene": prop("string"),
                    "id": prop("string", "Plan id"),
                    "mode": prop("string", "preview (default) or commit", extra: ["enum": ["preview", "commit"]]),
                    "planHash": prop("string", "Optional hash from preview to guarantee the same compiled plan"),
                    "seed": prop("integer", "Deterministic synthesis seed"),
                    "clock": clock,
                    "harmony": harmony,
                    "parts": prop(
                        "array", "1…12 parts",
                        extra: ["minItems": 1, "maxItems": 12, "items": part]),
                ], required: ["scene", "clock", "parts"])
        ) { [unowned self] a in
            let s = try requireStore()
            let scene = try s.scene(a.str("scene"))
            let mode = a["mode"]?.string ?? "preview"
            guard mode == "preview" || mode == "commit" else {
                throw ToolError("mode must be \"preview\" or \"commit\".")
            }
            let plan = try ScorePlan(json: .object(a))
            let result = try plan.compile()
            if let expected = a["planHash"]?.string ?? a["hash"]?.string {
                guard expected.lowercased() == result.hash.lowercased() else {
                    throw ToolError(
                        "planHash mismatch: preview compiled \(result.hash), not \(expected). Preview again before committing."
                    )
                }
            }
            guard result.clock.from >= 0, result.clock.from < scene.duration - 0.001 else {
                throw ToolError("clock.from must fall inside the scene (0…\(Format.number(scene.duration))s).")
            }
            if result.clock.roll != nil {
                guard result.clock.to <= scene.duration - 0.01 else {
                    throw ToolError(
                        "roll clock must end at least 0.01s before the scene end so its last onset can sound (scene \(Format.number(scene.duration))s)."
                    )
                }
            } else {
                guard result.clock.to <= scene.duration + 0.01 else {
                    throw ToolError(
                        "clock ends at \(Format.number(result.clock.to))s, after the scene's \(Format.number(scene.duration))s."
                    )
                }
            }
            var renderedParts: [(ScorePlan.CompiledPart, Stereo)] = []
            var totalFrames = 0
            var maxPeak: Float = 0
            for part in result.parts {
                let available = scene.duration - part.at
                guard available > 0 else {
                    throw ToolError("clock.from leaves no room to play part '\(part.id)'.")
                }
                let audio: Stereo
                do {
                    audio = try part.phrase.render(available: available)
                } catch {
                    throw ToolError("Part '\(part.id)' cannot render: \(error)")
                }
                totalFrames += audio.count
                guard totalFrames <= 180 * Int(Stereo.rate) else {
                    throw ToolError("Split this score into smaller calls (180s total stem duration per call).")
                }
                maxPeak = max(maxPeak, audio.peak)
                renderedParts.append((part, audio))
            }
            let peakLine =
                maxPeak > 0 ? String(format: "max stem peak %.1f dBFS", 20 * log10(Double(maxPeak))) : "silent stems"
            var renderLines: [String] = []
            for (part, audio) in renderedParts {
                let peak = audio.peak > 0 ? String(format: "%.1f dBFS", 20 * log10(Double(audio.peak))) : "silent"
                var line =
                    "render \(part.id): \(Format.number(audio.duration.rounded(places: 3)))s · peak \(peak) · at \(Format.number(part.at))s"
                if part.sceneEnd > scene.duration + 0.01 {
                    line += " (release clipped at scene end)"
                }
                renderLines.append(line)
            }
            var lines =
                [
                    "\(scene.id) rev \(scene.rev) · score plan '\(result.id)' · mode \(mode) · planHash \(result.hash)",
                    result.text,
                ] + renderLines
            if mode == "preview" {
                lines.append("forecast \(peakLine)")
                lines.append(
                    "preview only — nothing written. Re-run with mode:\"commit\" and planHash:\"\(result.hash)\" to write \(result.parts.count) part(s) atomically in one revision."
                )
                return text(lines.joined(separator: "\n"))
            }
            // Validate ids and build the complete scene before touching assets.
            var next = scene
            for part in result.parts {
                let old = scene.sound(part.id)
                if old != nil {
                    guard old?.phrase != nil && part.replace else {
                        throw ToolError(
                            "Choose a fresh id or set replace:true for an existing phrase (\(part.id))."
                        )
                    }
                }
                var op: [String: JSONValue] = part.extra
                op["op"] = "sound"
                op["id"] = .string(part.id)
                op["src"] = "pending.wav"
                op["role"] = .string(part.role)
                op["offset"] = .number(part.at)
                next = try SceneOps.apply([.object(op)], to: next).scene
                guard let index = next.sounds?.firstIndex(where: { $0.id == part.id }) else {
                    throw ToolError("Invalid clip id.")
                }
                next.sounds?[index].phrase = part.phrase
                next.sounds?[index].offset = part.at
            }
            try validate(next)
            var written: [String] = []
            var assetLines: [String] = []
            do {
                for (part, audio) in renderedParts {
                    guard let index = next.sounds?.firstIndex(where: { $0.id == part.id }) else {
                        throw ToolError("Missing part id.")
                    }
                    let name = try SoundPhrase.printAsset(audio, id: part.id, store: s)
                    written.append(name)
                    next.sounds?[index].src = name
                    assetLines.append("\(part.id) = \(name) · \(Format.number(audio.duration.rounded(places: 3)))s")
                }
                let saved = try saveValidated(
                    next, store: s, expectedRev: scene.rev,
                    summary: "score plan \(result.id) (\(result.parts.count) parts)")
                var out = [
                    "\(scene.id) rev \(saved.rev)",
                    "committed plan '\(result.id)' hash \(result.hash) · \(result.parts.count) part(s) in one revision",
                ]
                out += assetLines
                out.append(result.text)
                out.append(
                    "Check mix_check {scene, arc:{...}} and review_cut with picture. If audio_listen is available and permitted, hear the changed moments. Parts remain editable via sound_phrase."
                )
                return text(out.joined(separator: "\n"))
            } catch {
                for name in written {
                    try? FileManager.default.removeItem(at: s.assetsURL.appendingPathComponent(name))
                }
                throw error
            }
        }
    }
}
