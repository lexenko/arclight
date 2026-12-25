import ArclightCore
import ArclightPrompts
import Foundation

extension MCPServer {
    static let bridgeClipFields: Set<String> = [
        "src", "trim", "length", "gain", "fadeIn", "fadeOut", "mute", "pitch", "rate", "lowpass", "highpass",
        "reverb", "space", "reverse", "pan", "duck", "role", "eq", "width", "automation",
    ]

    private func morphNumber(_ value: JSONValue?, _ name: String) throws -> Double {
        guard let value, case .number(let d) = value, d.isFinite else {
            throw ToolError("\(name) must be a finite number.")
        }
        return d
    }

    private func morphInteger(_ value: JSONValue?, _ name: String) throws -> Int {
        let d = try morphNumber(value, name)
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
        let explicit = try a["contact"].map { try morphNumber($0, "contact") }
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
        } else {
            url = try AudioReviewPreparer.assetURL(src!, store: s)
            label = "asset \(src!)"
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
            let s = try requireStore()
            let motif = try a.str("id")
            guard motif.count <= 60, motif.allSatisfy({ $0.isLetter || $0.isNumber || $0 == "-" || $0 == "_" }) else {
                throw ToolError("id must be 1–60 characters using letters, numbers, - or _.")
            }
            let scene = try a["scene"]?.string.map { try s.scene($0) }
            let take = try morphTake(a, scene: scene, store: s)
            let contacts = try morphNumbers(a["contacts"], "contacts")
            let beats = try morphNumbers(a["beats"], "beats")
            let lambda = a["lambda"] != nil ? try morphNumber(a["lambda"], "lambda") : 0.5
            let omitBeat = a["omitBeat"] != nil ? try morphInteger(a["omitBeat"], "omitBeat") : nil
            let lock = a["lock"] != nil ? try morphIntegers(a["lock"], "lock") : []
            let midi = try morphNumbers(a["midi"], "midi")
            let keepTransientMs =
                a["keepTransientMs"] != nil ? try morphNumber(a["keepTransientMs"], "keepTransientMs") : 24
            let rubMs = a["rubMs"] != nil ? try morphNumber(a["rubMs"], "rubMs") : 160
            let scatter =
                a["scatterCents"] != nil
                ? try morphNumbers(a["scatterCents"], "scatterCents") : [140, 4]
            let t60 = a["t60"] != nil ? try morphNumber(a["t60"], "t60") : 0.8
            let duration =
                a["duration"] != nil
                ? try morphNumber(a["duration"], "duration")
                : max(1, (contacts.max() ?? 0) + max(0.6, t60 * 1.5))
            let peakDB = a["peakDB"] != nil ? try morphNumber(a["peakDB"], "peakDB") : -6
            let seed = a["seed"] != nil ? UInt64(max(0, try morphInteger(a["seed"], "seed"))) : 1
            let gain = a["gain"] != nil ? try morphNumber(a["gain"], "gain") : nil
            if let gain, !(0...4).contains(gain) { throw ToolError("gain must be 0…4.") }
            let overrideRole = a["role"]?.string
            if let overrideRole, !ProjectSound.roles.contains(overrideRole) {
                throw ToolError("role must be one of \(ProjectSound.roles.joined(separator: ", ")).")
            }
            let spec = GestureMorph.Spec(
                contacts: contacts, beats: beats, lambda: lambda, omitBeat: omitBeat, lock: lock, midi: midi,
                keepTransientMs: keepTransientMs, rubMs: rubMs, scatterCents: scatter, t60: t60, duration: duration,
                peakDB: peakDB, seed: seed)
            let outputs = try GestureMorph.render(source: take.audio, contact: take.contact, spec: spec)
            let parts: [(String, Stereo, String)] = [
                ("transient", outputs.transient, overrideRole ?? "sfx"),
                ("rub", outputs.rub, overrideRole ?? "sfx"),
                ("harmony", outputs.harmony, overrideRole ?? "music"),
            ]
            var head = [
                "motif \(motif) · \(take.label) · \(outputs.timing.times.count) beats · λ \(Format.number(lambda)) · chord "
                    + midi.map { String(format: "%g", $0) }.joined(separator: ", ")
            ]
            if let omit = outputs.timing.omittedBeat, let at = outputs.timing.omittedTime {
                head.append("omitted beat \(omit) at \(Format.number(at.rounded(places: 3)))s")
            }
            let place = scene != nil && a["place"]?.bool != false
            if place, let scene {
                let at = a["at"] != nil ? try morphNumber(a["at"], "at") : 0
                guard at >= 0, at < scene.duration else { throw ToolError("at must be inside the scene.") }
                let replace = a["replace"]?.bool == true
                var next = scene
                var ids: [String] = []
                for (suffix, _, role) in parts {
                    let id = "\(motif)-\(suffix)"
                    ids.append(id)
                    let exists = scene.sound(id) != nil
                    guard exists == replace else {
                        throw ToolError(
                            exists
                                ? "Choose a fresh motif id or set replace:true to replace existing sounds (\(id))."
                                : "replace:true expects an existing sound (\(id)); use a fresh motif id.")
                    }
                    var op: [String: JSONValue] = [
                        "op": "sound", "id": .string(id), "src": "pending.wav", "offset": .number(at),
                        "role": .string(role),
                    ]
                    if let gain { op["gain"] = .number(gain) }
                    next = try SceneOps.apply([.object(op)], to: next).scene
                }
                try validate(next)
                for (index, (suffix, lane, _)) in parts.enumerated() {
                    let id = ids[index]
                    guard let slot = next.sounds?.firstIndex(where: { $0.id == id }) else {
                        throw ToolError("Missing part id \(id).")
                    }
                    let asset = try SoundPhrase.printAsset(lane, id: "\(motif)-\(suffix)", store: s)
                    next.sounds?[slot].src = asset
                }
                let saved = try saveValidated(next, store: s, expectedRev: scene.rev, summary: "morph \(motif)")
                var lines = ["\(scene.id) rev \(saved.rev)"] + head
                for (index, (_, lane, _)) in parts.enumerated() {
                    let id = ids[index]
                    let asset = saved.sound(id)?.src ?? "?"
                    lines.append(
                        "\(id) = \(asset) · \(Format.number(lane.duration.rounded(places: 3)))s at \(Format.number(at))s"
                    )
                }
                lines.append(
                    "Three editable WAV parts share motif \(motif); adjust gain/fades independently in the scene.")
                return text(lines.joined(separator: "\n"))
            }
            var lines = head
            for (suffix, lane, _) in parts {
                let asset = try SoundPhrase.printAsset(lane, id: "\(motif)-\(suffix)", store: s)
                lines.append(
                    "\(motif)-\(suffix) = \(asset) · \(Format.number(lane.duration.rounded(places: 3)))s (not placed)")
            }
            return text(lines.joined(separator: "\n"))
        }
    }

    private func bridgeMarkedContact(src: String, id: String) -> Double? {
        if let motion = MotionRecording.find(src) ?? MotionRecording.find(id) {
            return SoundLibrary.motionItem(motion).contact
        }
        return Foley.recordings.first(where: { $0.id == src || $0.id == id })?.contact
    }

    private func bridgeFileDuration(_ clip: AudioRef, store s: ProjectStore) throws -> Double {
        _ = try AudioReviewPreparer.assetURL(clip.src, store: s)
        let url = SceneAudio.url(clip, assets: s.assetsURL)
        guard let info = SceneAudio.info(url), info.duration > 0 else {
            throw ToolError("Unreadable audio '\(clip.src)'.")
        }
        return info.duration
    }

    private func bridgeClip(
        _ value: JSONValue, existing: AudioRef?, extraKeys: Set<String>, direction: String
    ) throws -> (clip: AudioRef, fields: [String: JSONValue], promote: Bool) {
        guard let fields = value.object else { throw ToolError("\(direction) must be an object.") }
        guard let id = fields["id"]?.string, !id.isEmpty, id.count <= 90 else {
            throw ToolError("\(direction) needs an id.")
        }
        let allowed = Self.bridgeClipFields.union(["id", "promote"]).union(extraKeys)
        let unknown = Set(fields.keys).subtracting(allowed)
        guard unknown.isEmpty else {
            throw ToolError("Unknown \(direction) field(s): \(unknown.sorted().joined(separator: ", ")).")
        }
        var obj: [String: JSONValue]
        if let existing {
            obj = (try? JSONValue(encoding: existing).object) ?? ["src": .string(existing.src)]
        } else {
            obj = [:]
            guard let src = fields["src"]?.string, !src.isEmpty else {
                throw ToolError("'\(id)' is new — supply src (an audio file in assets/).")
            }
            obj["src"] = .string(src)
        }
        for key in Self.bridgeClipFields { if let v = fields[key], v != .null { obj[key] = v } }
        guard let src = obj["src"]?.string, !src.isEmpty else {
            throw ToolError("'\(id)' needs a source file in assets/.")
        }
        if let old = existing?.src, old != src { obj["phrase"] = nil }
        obj["id"] = .string(id)
        var clip = try JSONValue.object(obj).decoded(as: AudioRef.self)
        if clip.role == nil { clip.role = "sfx" }
        return (clip, fields, fields["promote"]?.bool == true)
    }

    func soundBridgeTool() -> Tool {
        Tool(
            name: "sound_bridge",
            description:
                "Place cross-scene J-cuts (incoming starts leadMs before the cut) and L-cuts (outgoing ends carryMs after the cut including its release) on the joined project soundtrack. Resolves the cut sample from actual scene frame counts, aligns a marked contact to ±1 sample with align:\"contact\", upserts clips by ID without touching unrelated soundtrack clips, and refuses double playback unless promote:true moves a scene clip onto the soundtrack. Re-run after picture edits.",
            schema: schema(
                [
                    "cut": prop("string", "Boundary as <sceneId>.in (the cut into that scene)"),
                    "incoming": prop(
                        "object",
                        "J-cut clip: {id, src?, leadMs, align:start|contact, contact?, role, gain, trim, rate, reverse?, ...}"
                    ),
                    "outgoing": prop(
                        "object",
                        "L-cut clip: {id, src?, at?, carryMs, role, gain, trim, rate, ...}"),
                    "promote": prop("boolean", "Allow moving matching scene sound clips onto the soundtrack"),
                    "preview": prop("boolean", "Report placement without saving"),
                ], required: ["cut"])
        ) { [unowned self] a in
            let s = try requireStore()
            let cutArg = try a.str("cut")
            guard cutArg.hasSuffix(".in") else { throw ToolError("cut must look like \"sceneB.in\".") }
            let sceneID = String(cutArg.dropLast(3))
            guard !sceneID.isEmpty else { throw ToolError("cut must name a scene before .in.") }
            let scenes = s.orderedScenes
            let fps = scenes.first?.fps ?? s.project.fps
            let cut = try SoundBridge.cut(scenes: scenes, fps: fps, before: sceneID)
            guard a["incoming"] != nil || a["outgoing"] != nil else {
                throw ToolError("Give incoming (J-cut), outgoing (L-cut), or both.")
            }
            let tracks = s.project.soundtrack ?? []
            let preview = a["preview"]?.bool == true
            let topPromote = a["promote"]?.bool == true
            var clips: [AudioRef] = []
            var placements: [SoundBridge.Placement] = []
            var promoteFlags: [Bool] = []
            if let value = a["incoming"], value != .null {
                let parsed = try bridgeClip(
                    value, existing: tracks.first { $0.id == value["id"]?.string },
                    extraKeys: ["leadMs", "align", "contact"], direction: "incoming")
                guard parsed.fields["at"] == nil else {
                    throw ToolError("incoming offset is computed from cut and leadMs; do not pass at.")
                }
                guard let lead = parsed.fields["leadMs"] else {
                    throw ToolError("incoming needs leadMs (milliseconds before the cut).")
                }
                let leadMs = try morphNumber(lead, "incoming.leadMs")
                let align = parsed.fields["align"]?.string ?? "start"
                guard ["start", "contact"].contains(align) else {
                    throw ToolError("incoming.align must be start or contact.")
                }
                let fileDuration = try bridgeFileDuration(parsed.clip, store: s)
                var contact: Double?
                if align == "contact" {
                    if let raw = parsed.fields["contact"], raw != .null {
                        contact = try morphNumber(raw, "incoming.contact")
                    } else {
                        contact = bridgeMarkedContact(src: parsed.clip.src, id: parsed.clip.id ?? "")
                    }
                    guard contact != nil else {
                        throw ToolError(
                            "contact alignment needs contact seconds in the source or a marked recording id.")
                    }
                }
                let placed = try SoundBridge.incoming(
                    parsed.clip, leadMs: leadMs, contact: contact, fileDuration: fileDuration, cutSample: cut.sample)
                clips.append(placed.clip)
                placements.append(placed.placement)
                promoteFlags.append(parsed.promote)
            }
            if let value = a["outgoing"], value != .null {
                let parsed = try bridgeClip(
                    value, existing: tracks.first { $0.id == value["id"]?.string },
                    extraKeys: ["carryMs", "at"], direction: "outgoing")
                guard parsed.fields["length"] == nil else {
                    throw ToolError("outgoing end is set by carryMs; remove length.")
                }
                guard let raw = parsed.fields["carryMs"] else {
                    throw ToolError("outgoing needs carryMs (milliseconds after the cut).")
                }
                let carryMs = try morphNumber(raw, "outgoing.carryMs")
                var clip = parsed.clip
                if let atValue = parsed.fields["at"], atValue != .null {
                    let at = try morphNumber(atValue, "outgoing.at")
                    guard abs(at) <= 86400 else { throw ToolError("outgoing.at is outside the timeline range.") }
                    clip.offset = at
                } else if tracks.first(where: { $0.id == clip.id }) == nil {
                    throw ToolError("'\(clip.id ?? "")' is new — supply at (its start on the joined timeline).")
                }
                let fileDuration = try bridgeFileDuration(clip, store: s)
                let placed = try SoundBridge.outgoing(
                    clip, carryMs: carryMs, fileDuration: fileDuration, cutSample: cut.sample)
                clips.append(placed.clip)
                placements.append(placed.placement)
                promoteFlags.append(parsed.promote)
            }
            guard Set(clips.compactMap(\.id)).count == clips.count else {
                throw ToolError("incoming and outgoing need different ids.")
            }
            // Prevent double playback of clips that are still scene sounds unless promoted.
            var removals: [String: [String]] = [:]
            var promoted: [String] = []
            for (i, clip) in clips.enumerated() {
                let id = clip.id ?? ""
                let owners = scenes.filter { $0.sound(id) != nil }
                guard !owners.isEmpty else { continue }
                guard promoteFlags[i] || topPromote else {
                    let names = owners.map(\.id).joined(separator: ", ")
                    throw ToolError(
                        "'\(id)' already plays as a scene sound in \(names). Pass promote:true to move it onto the joined soundtrack (removes the scene clip so it never plays twice)."
                    )
                }
                for owner in owners {
                    removals[owner.id, default: []].append(id)
                    promoted.append("\(id) from \(owner.id)")
                }
            }
            let updated = SoundBridge.upsert(tracks, clips)
            var project = s.project
            project.soundtrack = updated.isEmpty ? nil : updated
            try project.validateSoundtrack()
            let oldIDs = Set(tracks.compactMap(\.id))
            let added = clips.filter { !oldIDs.contains($0.id ?? "") }.count
            let changed = clips.count - added
            var lines = [
                "bridge \(cutArg) · cut \(Format.number(cut.time.rounded(places: 3)))s (sample \(cut.sample), fps \(Format.number(fps)))"
            ]
            for placement in placements {
                let direction = placement.isIncoming ? "incoming" : "outgoing"
                var line =
                    "\(direction) \(placement.id): offset \(Format.number(placement.offset.rounded(places: 3)))s (sample \(placement.offsetSample))"
                if let contact = placement.contact {
                    line += " · contact \(Format.number(contact.rounded(places: 3)))s"
                }
                if let lead = placement.lead { line += " · lead \(Format.number(lead.rounded(places: 3)))s" }
                if let roll = placement.preRoll { line += " · pre-roll \(Format.number(roll.rounded(places: 3)))s" }
                if let length = placement.length {
                    line += " · length \(Format.number(length.rounded(places: 3)))s"
                }
                line +=
                    " · end \(Format.number(placement.end.rounded(places: 3)))s"
                    + (placement.isIncoming ? "" : " (sample \(placement.endSample))")
                if let tail = placement.tail {
                    line += " · tail \(Format.number(tail.rounded(places: 3)))s"
                }
                if let truncation = placement.truncation, truncation > 0.0005 {
                    line += " · truncation \(Format.number(truncation.rounded(places: 3)))s"
                }
                if let shortfall = placement.shortfall, shortfall > 0.0005 {
                    line += " · shortfall \(Format.number(shortfall.rounded(places: 3)))s (take ends early)"
                }
                if placement.skipped > 0.0005 {
                    line += " · skipped \(Format.number(placement.skipped.rounded(places: 3)))s before 0"
                }
                lines.append(line)
            }
            if !promoted.isEmpty {
                lines.append((preview ? "would promote " : "promoted ") + promoted.joined(separator: ", "))
            }
            if !preview {
                for (sceneID, ids) in removals.sorted(by: { $0.key < $1.key }) {
                    guard let scene = scenes.first(where: { $0.id == sceneID }) else { continue }
                    let ops: [JSONValue] = ids.map { ["op": "sound", "id": .string($0), "remove": true] }
                    let applied = try SceneOps.apply(ops, to: scene).scene
                    _ = try saveValidated(
                        applied, store: s, expectedRev: scene.rev,
                        summary: "promote \(ids.joined(separator: ", ")) to soundtrack")
                }
                try s.update(project: project)
            }
            lines.append(
                "soundtrack: \(updated.count) clips (\(added) added, \(changed) updated, \(tracks.count) preserved) · "
                    + (preview ? "preview only, not saved" : "saved · re-run after picture edits to re-resolve the cut")
            )
            return text(lines.joined(separator: "\n"))
        }
    }
}
