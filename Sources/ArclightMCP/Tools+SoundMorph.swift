import ArclightCore
import ArclightPrompts
import Foundation

extension MCPServer {
    private func morphInteger(_ value: JSONValue?, _ name: String) throws -> Int {
        let d = try finiteNumber(value, name)
        guard d.rounded() == d, abs(d) <= 1_000_000 else { throw ToolError("\(name) must be an integer.") }
        return Int(d)
    }

    private func morphNumbers(_ value: JSONValue?, _ name: String, allowEmpty: Bool = false) throws -> [Double] {
        guard let raw = value?.array, allowEmpty || !raw.isEmpty else {
            throw ToolError("\(name) must be a non-empty array of numbers.")
        }
        return try raw.map { item in
            guard case .number(let d) = item, d.isFinite else {
                throw ToolError("\(name) must contain only finite numbers.")
            }
            return d
        }
    }

    private func morphIntegers(_ value: JSONValue?, _ name: String) throws -> [Int] {
        try morphNumbers(value, name, allowEmpty: true).map { d in
            guard d.rounded() == d, abs(d) <= 1_000_000 else { throw ToolError("\(name) must contain only integers.") }
            return Int(d)
        }
    }

    private func morphTake(
        _ a: [String: JSONValue], scene: Scene?, store s: ProjectStore
    ) throws -> (audio: Stereo, contact: Double, label: String) {
        let explicit = try a["contact"].map { try finiteNumber($0, "contact") }
        let sound = a["sound"]?.string, take = a["take"]?.string, src = a["src"]?.string
        let count = [sound, take, src].compactMap { $0 }.count
        guard count == 1 else {
            throw ToolError(
                "Give exactly one of sound (a scene clip id), take (local Foley/motion id) or src (project asset).")
        }
        var url: URL
        var defaultContact = 0.0
        let label: String
        if let sound {
            guard let scene else { throw ToolError("sound needs scene (the clip is looked up in that scene).") }
            guard let ref = scene.sound(sound) else { throw ToolError("no sound '\(sound)' in \(scene.id)") }
            url = SceneAudio.url(ref, assets: s.assetsURL)
            label = "sound \(sound)"
        } else if let take {
            if let motion = MotionRecording.find(take) {
                url = motion.asset
                defaultContact = SoundLibrary.motionItem(motion).contact ?? 0
            } else if let foley = Foley.recordings.first(where: { $0.id == take }) {
                url = foley.asset
                defaultContact = foley.contact ?? 0
            } else {
                throw ToolError("Unknown local recording '\(take)'. Use a foley- or motion- id from sound_search.")
            }
            label = "take \(take)"
        } else if let src {
            url = try AudioReviewPreparer.assetURL(src, store: s)
            label = "asset \(src)"
        } else {
            throw ToolError("Missing audio source.")
        }
        guard let audio = try? Stereo.read(url), audio.count >= 16 else {
            throw ToolError("Unreadable audio for \(label).")
        }
        return (audio, explicit ?? defaultContact, label)
    }

    func soundMorphTool() -> Tool {
        Tool(
            name: "sound_morph",
            description:
                "Move a physical Foley or project take through time and harmony. Splits the attack (keepTransientMs) from the rub body, repeats beat-locked contacts on a free→beat-locked curve t_i=(1−λ)tFree_i+λtBeat_i (with optional omitted beat and locked contacts), and drives a tuned modal resonator bank across target MIDI chord tones. Prints three editable WAV parts sharing one motif ID: dry transients, rub repeats and diffuse→ringing harmony. Optionally places them in a scene.",
            schema: schema(
                [
                    "id": prop("string", "Shared motif ID for the three editable parts and printed WAVs"),
                    "scene": prop("string", "Optional scene to place the three parts in"),
                    "at": prop("number", "Scene seconds for placement (default 0)"),
                    "sound": prop("string", "Take from this existing scene sound clip id"),
                    "take": prop("string", "Take from a local foley- or motion- recording id"),
                    "src": prop("string", "Take from this audio file in assets/"),
                    "contact": prop("number", "Attack time in the resolved take (s); defaults to catalog contact or 0"),
                    "contacts": prop(
                        "array", "Free contact times in seconds from the part start, strictly increasing",
                        extra: ["items": ["type": "number"]]),
                    "beats": prop(
                        "array", "Beat-locked target times paired with contacts, strictly increasing",
                        extra: ["items": ["type": "number"]]),
                    "lambda": prop("number", "0 free/diffuse … 1 beat-locked/ringing (default 0.5)"),
                    "omitBeat": prop("integer", "1-based contact index to leave out entirely"),
                    "lock": prop(
                        "array", "0-based contact indices pinned to their free time",
                        extra: ["items": ["type": "integer"]]),
                    "midi": prop(
                        "array", "Target MIDI chord tones for the resonator bank",
                        extra: ["items": ["type": "number"]]),
                    "keepTransientMs": prop("number", "Dry attack kept untouched (default 24 ms)"),
                    "rubMs": prop("number", "Rub body length after the transient (default 160 ms)"),
                    "scatterCents": prop(
                        "array", "[free, beat-locked] pitch scatter in cents (default [140, 4])",
                        extra: ["items": ["type": "number"]]),
                    "t60": prop("number", "Resonator decay T60 seconds (default 0.8)"),
                    "duration": prop("number", "Part length seconds; defaults to last contact + tail"),
                    "peakDB": prop("number", "Peak dBFS per printed part (−60…−1, default −6)"),
                    "seed": prop("integer", "Seed for cursor and scatter jitter"),
                    "role": prop(
                        "string", "Override role for all three parts (sfx/rub default sfx, harmony default music)"),
                    "gain": prop("number", "Clip gain 0…4 applied to all placed parts"),
                    "replace": prop("boolean", "Replace existing scene sounds with the same part IDs"),
                    "place": prop("boolean", "Set false to print assets without placing in a scene"),
                ], required: ["id", "contacts", "beats", "midi"])
        ) { [unowned self] a in
            try handleMorph(a)
        }
    }

    private func morphSpec(_ a: [String: JSONValue]) throws -> GestureMorph.Spec {
        let contacts = try morphNumbers(a["contacts"], "contacts")
        let beats = try morphNumbers(a["beats"], "beats")
        let lambda = a["lambda"] != nil ? try finiteNumber(a["lambda"], "lambda") : 0.5
        let omitBeat = a["omitBeat"] != nil ? try morphInteger(a["omitBeat"], "omitBeat") : nil
        let lock = a["lock"] != nil ? try morphIntegers(a["lock"], "lock") : []
        let midi = try morphNumbers(a["midi"], "midi")
        let keepTransientMs =
            a["keepTransientMs"] != nil ? try finiteNumber(a["keepTransientMs"], "keepTransientMs") : 24
        let rubMs = a["rubMs"] != nil ? try finiteNumber(a["rubMs"], "rubMs") : 160
        let scatter =
            a["scatterCents"] != nil
            ? try morphNumbers(a["scatterCents"], "scatterCents") : [140, 4]
        let t60 = a["t60"] != nil ? try finiteNumber(a["t60"], "t60") : 0.8
        let duration =
            a["duration"] != nil
            ? try finiteNumber(a["duration"], "duration")
            : max(1, (contacts.max() ?? 0) + max(0.6, t60 * 1.5))
        let peakDB = a["peakDB"] != nil ? try finiteNumber(a["peakDB"], "peakDB") : -6
        let seed = a["seed"] != nil ? UInt64(max(0, try morphInteger(a["seed"], "seed"))) : 1
        return GestureMorph.Spec(
            contacts: contacts, beats: beats, lambda: lambda, omitBeat: omitBeat, lock: lock, midi: midi,
            keepTransientMs: keepTransientMs, rubMs: rubMs, scatterCents: scatter, t60: t60, duration: duration,
            peakDB: peakDB, seed: seed)
    }

    private func handleMorph(_ a: [String: JSONValue]) throws -> [JSONValue] {
        let s = try requireStore()
        let motif = try a.str("id")
        guard motif.count <= 60, motif.allSatisfy({ $0.isLetter || $0.isNumber || $0 == "-" || $0 == "_" }) else {
            throw ToolError("id must be 1–60 characters using letters, numbers, - or _.")
        }
        let scene = try a["scene"]?.string.map { try s.scene($0) }
        let take = try morphTake(a, scene: scene, store: s)
        let spec = try morphSpec(a)
        let gain = a["gain"] != nil ? try finiteNumber(a["gain"], "gain") : nil
        if let gain, !(0...4).contains(gain) { throw ToolError("gain must be 0…4.") }
        let overrideRole = a["role"]?.string
        if let overrideRole, !ProjectSound.roles.contains(overrideRole) {
            throw ToolError("role must be one of \(ProjectSound.roles.joined(separator: ", ")).")
        }
        let outputs = try GestureMorph.render(source: take.audio, contact: take.contact, spec: spec)
        let parts: [(print: SoundPrint, role: String)] = [
            (SoundPrint(id: motif + "-transient", audio: outputs.transient), overrideRole ?? "sfx"),
            (SoundPrint(id: motif + "-rub", audio: outputs.rub), overrideRole ?? "sfx"),
            (SoundPrint(id: motif + "-harmony", audio: outputs.harmony), overrideRole ?? "music"),
        ]
        var head = [
            "motif \(motif) · \(take.label) · \(outputs.timing.times.count) beats · λ \(Format.number(spec.lambda)) · chord "
                + spec.midi.map { String(format: "%g", $0) }.joined(separator: ", ")
        ]
        if let omit = outputs.timing.omittedBeat, let at = outputs.timing.omittedTime {
            head.append("omitted beat \(omit) at \(Format.number(at.rounded(places: 3)))s")
        }
        let prints = parts.map(\.print)
        guard let scene, a["place"]?.bool != false else {
            let files = try s.printSounds(prints)
            let lines = zip(prints, files).map { $0.summary(file: $1) + " (not placed)" }
            return text((head + lines).joined(separator: "\n"))
        }
        let at = a["at"] != nil ? try finiteNumber(a["at"], "at") : 0
        guard at >= 0, at < scene.duration else { throw ToolError("at must be inside the scene.") }
        let replace = a["replace"]?.bool == true
        var next = scene
        for (part, role) in parts {
            let id = part.id
            let exists = scene.sound(id) != nil
            guard exists == replace else {
                throw ToolError(
                    exists
                        ? "Choose a fresh motif id or set replace:true to replace existing sounds (\(id))."
                        : "replace:true expects an existing sound (\(id)); use a fresh motif id.")
            }
            var fields: [String: JSONValue] = ["offset": .number(at), "role": .string(role)]
            if let gain { fields["gain"] = .number(gain) }
            try next.stageSound(id, fields: fields)
        }
        let saved = try savePrinted(next, parts: prints, store: s, summary: "morph \(motif)")
        var lines = ["\(scene.id) rev \(saved.rev)"] + head
        for part in prints {
            let file = saved.sound(part.id)?.src ?? "?"
            lines.append(part.summary(file: file) + " at \(Format.number(at))s")
        }
        lines.append(
            "Three editable WAV parts share motif \(motif); adjust gain/fades independently in the scene.")
        return text(lines.joined(separator: "\n"))
    }
}
