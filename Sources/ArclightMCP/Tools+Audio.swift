import ArclightCore
import ArclightPrompts
import Foundation

extension MCPServer {
    var soundLibrary: SoundLibrary { soundLibraryOverride ?? SoundLibrary() }

    func audioProvider() throws -> AudioProvider {
        if let p = audioProviderOverride { return p }
        guard ImageSettings.enabled, let p = KeychainStore.falProvider() else {
            throw ToolError(
                "AI audio needs the user's fal.ai key (Settings ▸ AI). Without it: sound_search (free sounds and music), sound_phrase (play recorded instruments), sound_synth (electronic tones) and voice_generate engine local (system voices) all work."
            )
        }
        return p
    }

    static let soundTools: Set<String> = [
        "sound_fit", "sound_synth", "sound_sketch", "sound_phrase", "sound_score", "sound_morph", "sound_bridge",
        "sound_search",
        "sound_import", "sound_generate", "voice_generate",
    ]

    func soundBrief() -> String {
        var s = Prompt.text("Runtime/Tools/Guide/sound-brief")
        if let direction = store?.project.audioDirection {
            s += "\nConfirmed audio direction " + compactJSON(direction)
        }
        if let url = store?.url, let notes = SoundNotes.read(url) { s += "\nThis project's sound notes:\n" + notes }
        return s
    }

    func transcriptProvider() throws -> TranscriptProvider {
        if let p = transcriptProviderOverride { return p }
        guard ImageSettings.enabled, let p = KeychainStore.falProvider() else {
            throw ToolError(
                "Word timings need the user's fal.ai key (Settings ▸ AI). Without it, audio_analyze {markers:\"phrases\"} gives the start of each sentence from the pauses."
            )
        }
        return p
    }

    static let placeProps: [String: JSONValue] = [
        "scene": prop("string", "Scene id"),
        "at": prop("number", "Start s"),
        "as": prop("string", nil, extra: ["enum": ["sound", "audio"]]),
        "id": prop("string"),
        "gain": prop("number", "0…4"),
        "fadeIn": prop("number", "s"),
        "fadeOut": prop("number", "s"),
        "pitch": prop("number", "Semitones −24…24"),
        "rate": prop("number", "0.25…4 speed (changes the played length)"),
        "lowpass": prop("number", "Hz"),
        "highpass": prop("number", "Hz"),
        "reverb": prop("number", "0…1"),
        "space": prop("string", nil, extra: ["enum": .array(ClipFX.spaces.map { .string($0) })]),
        "reverse": prop("boolean", "Play backwards"),
        "pan": prop("number", "−1…1"),
        "duck": prop("number", "0…40 dB under speech"),
        "mute": prop("boolean", "Place silent"),
        "trim": prop("number", "Source trim s"), "length": prop("number", "Playback length s"),
        "follow": prop(
            "string", "Scene sound only. Follow this layer id when its start moves, preserving the timing offset."),
        "minimumIntensity": prop(
            "string",
            "Scene sounds only. Keep anchors sparse (default), support balanced and optional fills full. Independent of gain.",
            extra: ["enum": ["sparse", "balanced", "full"]]),
        "role": prop("string", "voice/music/ambience/sfx"), "width": prop("number", "Stereo 0…2"),
        "eq": prop("array", "[low,mid,high] dB", extra: ["items": ["type": "number"]]),
        "automation": prop(
            "array", "[seconds,gain] pairs", extra: ["items": ["type": "array", "items": ["type": "number"]]]),
        "level": prop(
            "number",
            "dB relative to the reference. Effects follow quieter background music when no reference is set. Otherwise −16 LUFS. Overrides gain."
        ),
    ]

    static func with(place extra: [String: JSONValue]) -> [String: JSONValue] {
        placeProps.merging(extra) { $1 }
    }

    static let placeFields = [
        "gain", "fadeIn", "fadeOut", "length", "trim", "pitch", "rate", "lowpass", "highpass", "reverb", "space",
        "reverse", "pan", "duck", "mute", "eq", "automation", "role", "width", "minimumIntensity", "follow",
    ]

    // Measure the existing bed once per edit. A short, bright accent should not
    // inherit the delivery loudness target when the music is deliberately quiet.
    func musicBaseline(in scene: Scene, assets: URL, range: Range<Int>) -> Double? {
        for ref in scene.arrangedSounds where ref.role == "music" && ref.mute != true && !ref.src.isEmpty {
            let url = SceneAudio.url(ref, assets: assets)
            let stamp = FileStamp.of(url.path)
            if let cached = lastBed, cached.ref == ref, cached.url == url, cached.stamp == stamp,
                cached.duration == scene.duration
            {
                if cached.span.overlaps(range) { return cached.level }
                continue
            }
            guard let duration = SceneAudio.info(url)?.duration, duration <= 180,
                let file = try? Stereo.read(url),
                let stem = SceneMix.stem(ref, file: file, duration: scene.duration),
                stem.range.overlaps(range)
            else { continue }
            let level = Loudness.integrated(Loudness.kWeighted(stem.audio))
            guard level > -70 else { continue }
            lastBed = (url, stamp, ref, scene.duration, stem.range, level)
            return level
        }
        return nil
    }

    func place(_ asset: String, _ a: [String: JSONValue], store s: ProjectStore, defaultAs: String) throws -> [String] {
        var fields: [String: JSONValue] = ["src": .string(asset)]
        for k in Self.placeFields { if let v = a[k], v != .null { fields[k] = v } }
        if let at = a["at"]?.double, at != 0 { fields["offset"] = .number(at) }
        var candidate = try JSONValue.object(fields).decoded(as: AudioRef.self)
        candidate.gain = 1
        let played = SceneAudio.url(candidate, assets: s.assetsURL)
        guard let sid = a["scene"]?.string else {
            let head = (try? AudioDescriptors.measure(played)).map { ["measured: " + $0.line] } ?? []
            return head + [
                "not placed: add it with scene_apply {\"op\":\"sound\",\"src\":\"\(asset)\",\"offset\":t} or {\"op\":\"scene\",\"audio\":{\"src\":\"\(asset)\"}}"
            ]
        }
        let scene = try s.scene(sid)
        let at = a["at"]?.double ?? 0
        let file = try Stereo.read(played)
        let slice = SceneMix.stem(candidate, file: file, duration: scene.duration)
        let measured = slice.map { AudioDescriptors.measure($0.audio) }
        let head =
            measured.map { ["Audible slice at unity, before ducking, measured: " + $0.line] }
            ?? ["Warning: this clip falls outside the audible range. Check at, trim and length."]
        let mode = a["as"]?.string ?? (scene.audio != nil && defaultAs == "audio" ? "sound" : defaultAs)
        let refLufs: Double? =
            mode == "audio"
            ? nil
            : scene.audio.flatMap { r in
                guard r.mute != true, let reference = try? Stereo.read(SceneAudio.url(r, assets: s.assetsURL)),
                    let stem = SceneMix.stem(r, file: reference, duration: scene.duration, isRef: true)
                else { return nil }
                let l = Loudness.integrated(Loudness.kWeighted(stem.audio))
                return l > -100 ? l : nil
            }
        var bed: Double?
        if let lv = a["level"]?.double, let m = measured, m.momentaryMax > -100, mode != "audio" {
            if refLufs == nil, candidate.role != "music", candidate.role != "voice", let slice {
                bed = musicBaseline(in: scene, assets: s.assetsURL, range: slice.range)
            }
            let baseline = refLufs ?? min(-16, bed ?? -16)
            let g = pow(10, (baseline + lv - m.momentaryMax) / 20)
            fields["gain"] = .number(min(4, max(0, g)).rounded(places: 3))
        }
        let op: JSONValue
        let label: String
        if mode == "audio" {
            guard fields["follow"] == nil else { throw ModelError.invalid("Use follow on sound clips only") }
            op = .object(["op": "scene", "audio": .object(fields)])
            label = scene.audio.map { "scene audio (replaced \($0.src))" } ?? "scene audio"
        } else {
            let id = a["id"]?.string ?? SceneOps.uniqueSoundId(asset, in: scene.sounds ?? [])
            var f = fields
            f["op"] = "sound"; f["id"] = .string(id)
            op = .object(f)
            label = "sound \(id)"
        }
        let applied = try SceneOps.apply([op], to: scene)
        let saved = try saveValidated(applied.scene, store: s, expectedRev: scene.rev, summary: "add \(label)")
        var lines = head + ["\(label) at \(Format.number(at))s in \(sid) (rev \(saved.rev))"]
        if mode == "audio", let old = scene.audio {
            var restore = "{\"src\":\"\(old.src)\""
            if let o = old.offset, o != 0 { restore += ",\"offset\":\(Format.number(o))" }
            restore += "}"
            lines.append(
                "WARNING: this replaced the scene audio '\(old.src)' — the previous voiceover is out of the scene (its file stays in assets/). Restore it with scene_apply {\"scene\":\"\(sid)\",\"ops\":[{\"op\":\"scene\",\"audio\":\(restore)}]}, or place the new file as a sound (as:\"sound\") to keep both."
            )
        }
        if a["mute"]?.bool == true { lines.append("note: placed muted — it stays silent until mute:false") }
        if let m = measured, mode != "audio" {
            let g = fields["gain"]?.double ?? 1
            let lvl = (m.momentaryMax + 20 * log10(max(g, 1e-6))).rounded(places: 1)
            var l = "level in the mix before ducking \(Format.number(lvl)) LUFS at gain \(Format.number(g))"
            if let r = refLufs, scene.audio?.role == nil || scene.audio?.role == "voice" {
                let d = (lvl - r).rounded(places: 1)
                l +=
                    d >= 0
                    ? ": \(Format.number(d)) dB OVER the scene audio (\(Format.number(r.rounded(places: 1))) LUFS) — too loud for an effect under a voice"
                    : ": \(Format.number(-d)) dB under the scene audio (\(Format.number(r.rounded(places: 1))) LUFS)"
            }
            if let bed { l += " · overlapping music \(Format.number(bed.rounded(places:1))) LUFS" }
            if g >= 3.99 { l += " (gain is at its limit of 4)" }
            lines.append(l + ". Run mix_check when the sound edits are done.")
        }
        if let clip = slice?.clip, clip.end > saved.duration + 0.05, mode == "audio" {
            lines.append(
                "note: the audio ends at \(Format.number(clip.end.rounded(places: 1)))s, the scene \(Format.number(saved.duration))s — it is cut at the scene end (fadeOut softens it), or lengthen the scene"
            )
        }
        if let m = measured {
            let sug = SoundAudit.suggestions(
                m, fields: fields, refLufs: scene.audio?.role == nil || scene.audio?.role == "voice" ? refLufs : nil,
                isMusic: a["role"]?.string == "music")
            if !sug.isEmpty { lines.append("suggestions (not applied): " + sug.joined(separator: "; ")) }
        }
        if mode == "sound" {
            lines += Self.repetitionNotes(saved.audibleClips)
        }
        return lines
    }

    func audioSource(_ a: [String: JSONValue], store s: ProjectStore) throws -> (ref: AudioRef, scene: Scene?) {
        guard let sid = a["scene"]?.string else { return (AudioRef(src: try a.str("src")), nil) }
        let sc = try s.scene(sid)
        if let id = a["sound"]?.string {
            guard let r = sc.sound(id) else { throw ToolError("no sound '\(id)' in \(sid)") }
            return (r, sc)
        }
        guard let r = sc.audio else {
            throw ToolError("\(sid) has no audio — pass sound (a clip id) or src (a file)")
        }
        return (r, sc)
    }

    func info(_ asset: String, store s: ProjectStore) -> String {
        guard let i = SceneAudio.info(s.assetsURL.appendingPathComponent(asset)) else { return asset }
        return "\(asset) (\(Format.number(i.duration.rounded(places: 2)))s)"
    }

    func audioTools() -> [Tool] {
        [
            soundFitTool(), soundSearchTool(),
            soundImportTool(),
            soundSketchTool(), soundPhraseTool(), soundScoreTool(), soundMorphTool(), soundBridgeTool(),
            soundSynthTool(),
            soundGenerateTool(),
            voiceGenerateTool(),
            audioAnalyzeTool(),
            audioTranscribeTool(),
            soundNotesTool(),
            mixCheckTool(),
            audioAuditTool(),
        ]
    }

    private func soundSearchTool() -> Tool {
        Tool(
            name: "sound_search",
            description:
                "Find recordings by action or material. Empty query lists ALL local Foley and motion recordings (59) with contact times and family counts. Zero local matches return honest proxies (never fake matches) and the paid path. Auto tries local before Openverse (remote query). Use kind music with empty query for included instrumental tracks. Gesture banks keys/trace are not listed here: use sound_fit or audio_listen take.",
            schema: schema(
                [
                    "query": prop("string", "English keywords or empty for offline catalog"),
                    "source": prop("string", nil, extra: ["enum": ["auto", "local", "online"]]),
                    "kind": prop("string", nil, extra: ["enum": ["sfx", "music", "any"]]),
                    "max_seconds": prop("number"),
                    "min_seconds": prop("number"),
                    "limit": prop("integer", "1–100 (default 100 for an empty query, 12 otherwise)"),
                    "any_license": prop("boolean", "Include NC/ND"),
                    "measure": prop("boolean", "Measure top 5"),
                ], required: ["query"]),
            readOnly: true
        ) { [unowned self] a in
            let q = a["query"]?.string?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            guard let source = SoundLibrary.Source(rawValue: a["source"]?.string ?? "auto") else {
                throw ToolError("Invalid sound source")
            }
            let kind = SoundLibrary.Kind(rawValue: a["kind"]?.string ?? "any") ?? .any
            let limit = try SafeNumber.int(a["limit"]?.double ?? (q.isEmpty ? 100 : 12), "limit", in: 1...100)
            let lib = soundLibrary
            let maxS = a["max_seconds"]?.double, minS = a["min_seconds"]?.double
            let commercial = a["any_license"]?.bool != true
            let items = try blocking {
                try await lib.search(
                    q, kind: kind, limit: limit, minSeconds: minS, maxSeconds: maxS, commercial: commercial,
                    source: source)
            }
            guard !items.isEmpty else {
                return text(Self.noSoundMatch(q, source: source, kind: kind))
            }
            if q.isEmpty, kind != .music, a["measure"]?.bool != true {
                var out = items.map { item in
                    let point = item.contact.map { ", contact +\(Format.number($0))s" } ?? ""
                    return "\(item.id) (\(Format.number(item.duration ?? 0))s\(point)) \(item.title)"
                }.joined(separator: "\n")
                let counts = SoundLibrary.familyCounts(items)
                if !counts.isEmpty {
                    out +=
                        "\nLocal summary: \(items.count) item(s) — "
                        + counts.map { "\($0.family) \($0.count)" }.joined(separator: " · ") + "."
                }
                out += "\n" + SoundLibrary.gestureHintText
                out +=
                    "\nLocal recordings (motion-: included, foley-: CC0). sound_import takes at (start) or contact_at (marked contact)."
                return text(out)
            }
            var measures: [String: String] = [:]
            if a["measure"]?.bool == true {
                for item in items.prefix(5) {
                    if let d = try? blocking({ try await lib.measure(item) }) { measures[item.id] = d.line }
                }
            }
            var notes: [String] = []
            if let group = SoundLibrary.proxyGroups(for: q).first, items.count <= 2, source != .online {
                notes.append(
                    "limited local palette — \(group.summary). Honest proxies (approximations, not exact matches): "
                        + group.proxies.map { "\($0.id) (\($0.note))" }.joined(separator: "; ") + ".")
            }
            if let hint = SoundLibrary.gestureHint(for: q, items: items) { notes.append(hint) }
            notes.append(
                "sound_import {sound: id, scene, at} to use one (free; credits go to assets/CREDITS.md).")
            let tail = "\n" + notes.joined(separator: "\n")
            return text(
                items.map { $0.line + (measures[$0.id].map { "\n    measured: " + $0 } ?? "") }.joined(
                    separator: "\n") + tail)
        }
    }

    private static func noSoundMatch(_ q: String, source: SoundLibrary.Source, kind: SoundLibrary.Kind) -> String {
        var lines: [String] = []
        if source == .online {
            lines.append("no online match for “\(q)”.")
        } else if kind == .music {
            lines.append("no bundled local music match for “\(q)”.")
        } else {
            lines.append("no local match for “\(q)” in the bundled recordings.")
        }
        let banks = SoundLibrary.gestureBankMatches(for: q)
        for bank in banks {
            lines.append(
                "bundled gesture bank (not listed by sound_search): \(bank.id) — \(bank.title). Use \(bank.usage).")
        }
        for group in SoundLibrary.proxyGroups(for: q).prefix(2) {
            lines.append("\(group.summary):")
            for proxy in group.proxies {
                lines.append("  honest proxy, not a match — \(proxy.id): \(proxy.note)")
            }
            if let hint = group.offlineHint { lines.append("  next: \(hint)") }
        }
        if banks.isEmpty, let hint = SoundLibrary.gestureHint(for: q, items: []) {
            lines.append(hint)
        }
        if lines.count == 1 {
            lines.append(
                "Try a shorter action or material, list every local recording with sound_search {query:\"\", source:\"local\"}, or search online with source:\"online\"."
            )
        }
        lines.append(
            "Paid path for a genuinely missing sound: sound_generate {prompt, purpose:\"effect\"|\"ambience\"|\"score\", dryRun:true} preflights with zero network; free offline path: sound_phrase (sustained voices, notes, texture) and sound_synth. Never fill a requested score with silence."
        )
        return lines.joined(separator: "\n")
    }

    private func soundImportTool() -> Tool {
        Tool(
            name: "sound_import",
            description:
                "Import a local or online recording by id, log credits and optionally place. at = file start. For marked recordings use contact_at instead to sync its marked action.",
            schema: schema(
                MCPServer.with(place: [
                    "sound": prop("string", "Id from sound_search"),
                    "contact_at": prop("number", "Scene seconds of local contact. Use instead of at, without reverse."),
                    "name": prop("string"),
                    "trim": prop("number", "Skip s"),
                    "length": prop("number", "s"),
                ]), required: ["sound"])
        ) { [unowned self] a in
            let s = try requireStore()
            let id = try a.str("sound")
            guard id.allSatisfy({ $0.isLetter || $0.isNumber || $0 == "-" }) else {
                throw ToolError("'\(id)' isn't a sound id from sound_search")
            }
            if let sid = a["scene"]?.string {
                let scene = try s.scene(sid)
                if let point = a["contact_at"]?.double, !(0..<scene.duration).contains(point) {
                    throw ToolError("The marked contact must fall inside the scene.")
                }
            }
            let lib = soundLibrary
            let name = a["name"]?.string
            var placement = a
            if MotionRecording.find(id) != nil && placement["level"] == nil && placement["gain"] == nil {
                placement["level"] = -12
            }
            if Music.find(id) != nil && placement["role"] == nil { placement["role"] = "music" }
            if let when = a["contact_at"]?.double {
                guard a["scene"]?.string != nil, a["at"] == nil, a["reverse"]?.bool != true,
                    let point = MotionRecording.find(id).flatMap({ SoundLibrary.motionItem($0).contact })
                        ?? Foley.recordings.first(where: { $0.id == id })?.contact
                else {
                    throw ToolError("contact_at requires scene and a marked local recording without at or reverse.")
                }
                let rate = a["rate"]?.double ?? 1
                guard (0.25...4).contains(rate) else { throw ToolError("Invalid rate") }
                let preRoll = point / rate - (a["trim"]?.double ?? 0)
                guard preRoll >= 0, preRoll < (a["length"]?.double ?? .infinity) else {
                    throw ToolError("The selected range excludes the contact.")
                }
                placement["at"] = .number(when - preRoll)
            }
            let r = try blocking { try await lib.importSound(id, name: name, store: s) }
            var lines = [
                "asset \(info(r.asset, store: s)) — “\(r.item.title)” from \(r.item.source), \(r.item.licenseName)"
                    + (r.item.needsCredit
                        ? "; credit needed: \(r.item.credit) (saved in assets/CREDITS.md)" : "; no credit needed")
            ]
            if let events = r.item.events { lines.append("Take notes before trim and speed changes: " + events) }
            lines += try place(
                r.asset, placement, store: s,
                defaultAs: Music.find(id) == nil && a["role"]?.string == "music" ? "audio" : "sound")
            return text(lines.joined(separator: "\n"))
        }
    }

    private func soundSynthTool() -> Tool {
        Tool(
            name: "sound_synth",
            description:
                "Electronic tones and test signals on device. Use for an explicitly synthetic aesthetic. For physical actions use sound_search recordings.",
            schema: schema(
                MCPServer.with(place: [
                    "preset": prop(
                        "string", nil,
                        extra: ["enum": .array(SoundSynth.Preset.allCases.map { .string($0.rawValue) })]),
                    "duration": prop("number", "s"),
                    "pitch": prop("number", "Semitones −24…24"),
                    "soft": prop("number", "0…1 softness"),
                    "seed": prop("integer"),
                    "name": prop("string"),
                ]), required: ["preset"])
        ) { [unowned self] a in
            let s = try requireStore()
            guard let p = SoundSynth.Preset(rawValue: try a.str("preset")) else {
                throw ToolError(
                    "unknown preset — one of " + SoundSynth.Preset.allCases.map(\.rawValue).joined(separator: ", "))
            }
            if let sid = a["scene"]?.string { _ = try s.scene(sid) }
            let d = try a["duration"]?.double.map { try SafeNumber.positive($0, "duration", max: 30) }
            let pitch = min(24, max(-24, a["pitch"]?.double ?? 0))
            let seed = UInt64(max(0, a["seed"]?.double ?? 1))
            let soft = min(1, max(0, a["soft"]?.double ?? 0))
            let asset = try SoundSynth.write(
                p, duration: d, pitch: pitch, seed: seed, soft: soft, name: a["name"]?.string, store: s)
            var lines = ["asset \(info(asset, store: s)) — synthesised \(p.rawValue) (free)"]
            var placeArgs = a
            placeArgs["pitch"] = nil
            lines += try place(asset, placeArgs, store: s, defaultAs: "sound")
            return text(lines.joined(separator: "\n"))
        }
    }

    private func soundGenerateTool() -> Tool {
        Tool(
            name: "sound_generate",
            description:
                "Generate AI SFX, ambience or music (fal.ai, paid; prefer bundled sound_search recordings and offline sound_phrase/sound_synth first). Pass dryRun:true for a zero-network preflight with normalized seconds, max submissions and fallback chain. One paid submission by default; automatic fallback only with fallback:true. Silent or corrupt output is rejected before saving or placing, and failures name an offline sound_phrase fallback so a scene is never left scoreless.",
            schema: schema(
                MCPServer.with(place: [
                    "kind": prop("string", nil, extra: ["enum": ["sfx", "music"]]),
                    "purpose": prop(
                        "string", "Routing and role: effect, ambience or score",
                        extra: ["enum": ["effect", "ambience", "score"]]),
                    "prompt": prop("string"),
                    "duration": prop(
                        "number",
                        "s (clamped to provider limits; kind music needs an explicit duration unless a scene cue or confirmSeconds is given)"
                    ),
                    "confirmSeconds": prop(
                        "number",
                        "Confirm an implicit music cue longer than 30 s; must cover the requested seconds"),
                    "loop": prop("boolean"),
                    "instrumental": prop("boolean"),
                    "model": prop(
                        "string", "A catalog audio model id; other fal ids need advancedModel:true"),
                    "advancedModel": prop(
                        "boolean", "Allow a non-catalog fal model id (unverified route, price unavailable)"),
                    "dryRun": prop("boolean", "Preflight only: no network, no approval, no charge"),
                    "fallback": prop(
                        "boolean",
                        "Allow automatic fallback models on request errors (each is a separate paid approval)"
                    ),
                    "maxAttempts": prop(
                        "integer", "Total paid submissions allowed, 1–4 (default 1; 2 when fallback:true)"),
                    "force": prop(
                        "boolean", "Generate anew even when the same request hash already has a saved asset"),
                    "name": prop("string"),
                ]), required: ["prompt"])
        ) { [unowned self] a in
            let s = try requireStore()
            let purpose: AudioAI.Purpose?
            if let raw = a["purpose"]?.string {
                guard let parsed = AudioAI.Purpose(rawValue: raw) else {
                    throw soundGenerateFailure("purpose must be effect, ambience or score")
                }
                purpose = parsed
            } else {
                purpose = nil
            }
            let kindArg = a["kind"]?.string
            if let kindArg, kindArg != "sfx" && kindArg != "music" {
                throw soundGenerateFailure("kind must be sfx or music")
            }
            var kind: AudioAI.Kind = kindArg == "music" ? .music : .sfx
            if let purpose {
                switch purpose {
                case .score: kind = .music
                case .effect: kind = .sfx
                case .ambience: if kindArg == nil { kind = .sfx }
                }
            }
            let fallback = a["fallback"]?.bool == true
            let dryRun = a["dryRun"]?.bool == true
            let force = a["force"]?.bool == true
            let advanced = a["advancedModel"]?.bool == true
            var maxAttempts = 1
            if let m = a["maxAttempts"]?.double {
                maxAttempts = try SafeNumber.int(m, "maxAttempts", in: 1...4)
            } else if fallback {
                maxAttempts = 2
            }
            var r = AudioAI.Request(kind: kind, prompt: try a.str("prompt"))
            r.purpose = purpose
            r.fallback = fallback
            r.maxAttempts = maxAttempts
            r.force = force
            var scene: Scene?
            if let sid = a["scene"]?.string {
                do { scene = try s.scene(sid) } catch { throw soundGenerateFailure("\(error)") }
            }
            if let d = a["duration"]?.double {
                do { r.duration = try SafeNumber.positive(d, "duration", max: 600) } catch {
                    throw soundGenerateFailure("\(error)")
                }
            }
            let confirmSeconds: Double?
            if let c = a["confirmSeconds"]?.double {
                guard c.isFinite, c > 0, c <= 600 else {
                    throw soundGenerateFailure("confirmSeconds must be a number above 0 and at most 600")
                }
                confirmSeconds = c
            } else {
                confirmSeconds = nil
            }
            var musicWarning: String?
            if r.duration == nil, kind == .music {
                let at = a["at"]?.double ?? 0
                let cue = scene.map { max(0, $0.duration - at) } ?? 0
                if cue > 0 {
                    if cue > 30 {
                        if let confirm = confirmSeconds {
                            guard confirm + 0.001 >= cue else {
                                throw soundGenerateFailure(
                                    "kind music without duration would request \(Format.number(cue.rounded(places: 2)))s (> 30s); confirmSeconds \(Format.number(confirm)) does not cover it. Pass duration or confirmSeconds ≥ \(Format.number(cue.rounded(places: 2)))."
                                )
                            }
                            r.duration = cue
                        } else if dryRun {
                            r.duration = cue
                            musicWarning =
                                "music without duration would request \(Format.number(cue.rounded(places: 2)))s (> 30s): pass duration or confirmSeconds ≥ \(Format.number(cue.rounded(places: 2))) before a paid call"
                        } else {
                            throw soundGenerateFailure(
                                "kind music without duration would request \(Format.number(cue.rounded(places: 2)))s (> 30s) — pass an explicit duration, or confirmSeconds ≥ \(Format.number(cue.rounded(places: 2))) to approve it, or dryRun:true to preflight. Nothing was requested."
                            )
                        }
                    } else {
                        r.duration = cue
                    }
                } else if let confirm = confirmSeconds {
                    r.duration = confirm
                } else if dryRun {
                    musicWarning =
                        "kind music has no duration and no scene cue: provider default length applies unless duration (3–600s) is supplied"
                }
            }
            r.loop = a["loop"]?.bool ?? (purpose == .ambience)
            r.instrumental = a["instrumental"]?.bool ?? true
            if let m = a["model"]?.string?.lowercased(), !m.isEmpty {
                guard FalProvider.isModelID(m) else {
                    throw soundGenerateFailure("model '\(m)' isn't a fal model id")
                }
                if AudioCatalog.entry(m) == nil, !advanced {
                    throw soundGenerateFailure(
                        "model '\(m)' isn't in Arclight's audio catalog (\(AudioCatalog.all.map(\.id).joined(separator: ", "))). Pass a catalog model or advancedModel:true to use an unverified endpoint (price unavailable)."
                    )
                }
                r.model = m
                r.advancedModel = advanced
            }
            let estimate: AudioAI.Estimate
            do {
                estimate = try AudioAI.preflight(r)
            } catch {
                throw soundGenerateFailure("\(error)")
            }
            let hash = AudioAI.requestHash(r, model: estimate.model, seconds: estimate.seconds)
            let reuse = force ? nil : AudioJobLedger.generation(forHash: hash, in: s)
            if dryRun {
                var preflight: [String: JSONValue] = [
                    "dryRun": true,
                    "model": .string(estimate.model),
                    "purpose": .string(estimate.purpose?.rawValue ?? "voice"),
                    "requestedSeconds": estimate.requestedSeconds.map { .number($0) } ?? .null,
                    "normalizedSeconds": estimate.seconds.map { .number($0) } ?? .null,
                    "clampedFrom": estimate.clampedFrom.map { .number($0) } ?? .null,
                    "submissionsAtMost": .number(Double(estimate.submissionsAtMost)),
                    "fallbackChain": .array(estimate.fallbackChain.map { .string($0) }),
                    "priceNote": .string(estimate.priceNote),
                    "offlineFallback": "sound_phrase",
                    "existingAsset": reuse.map { .string($0.asset) } ?? .null,
                ]
                if let musicWarning {
                    preflight["needsConfirmSeconds"] = true
                    preflight["warning"] = .string(musicWarning)
                }
                if estimate.advancedModel {
                    preflight["advancedWarning"] = .string(
                        "advancedModel: unverified endpoint, price unavailable; catalog models are safer")
                }
                let lines = [
                    "preflight (dry-run: no network, no approval, no charge):",
                    compactJSON(JSONValue.object(preflight)),
                    "offline first: sound_phrase (sustained voices, notes, texture) and sound_synth cost nothing; a real paid call needs the same request without dryRun:true.",
                ]
                return text(lines.joined(separator: "\n"))
            }
            let defaultAs = kind == .music ? "audio" : "sound"
            var placement = a
            if placement["role"] == nil {
                let resolved = estimate.purpose ?? (kind == .music ? .score : .effect)
                placement["role"] =
                    resolved == .score ? "music" : (resolved == .ambience ? "ambience" : "sfx")
            }
            if let reuse {
                var lines = [
                    "asset \(info(reuse.asset, store: s)) — reused existing generation; no new charge (matching request hash \(String(hash.prefix(12)))…; pass force:true to generate a new one)"
                ]
                lines += try place(reuse.asset, placement, store: s, defaultAs: defaultAs)
                return text(lines.joined(separator: "\n"))
            }
            let provider: AudioProvider
            do {
                provider = try authorized(
                    audioProvider(), operation: "sound_generate", detail: soundApprovalDetail(estimate))
            } catch {
                throw soundGenerateFailure("\(error)")
            }
            let req = r, name = a["name"]?.string
            let res: AudioAI.Result
            do {
                res = try blocking { try await AudioAI.generate(req, name: name, store: s, provider: provider) }
            } catch {
                throw soundGenerateFailure("\(error)")
            }
            if res.reused {
                var lines = [
                    "asset \(info(res.asset, store: s)) — reused existing generation; no new charge (pass force:true to generate a new one)"
                ]
                lines += try place(res.asset, placement, store: s, defaultAs: defaultAs)
                return text(lines.joined(separator: "\n"))
            }
            var lines = [
                "asset \(info(res.asset, store: s)) by \(AudioCatalog.entry(res.model)?.label ?? res.model) (fal.ai, paid)"
            ]
            if !res.failed.isEmpty { lines.append("tried first: " + res.failed.joined(separator: "; ")) }
            lines += try place(res.asset, placement, store: s, defaultAs: defaultAs)
            return text(lines.joined(separator: "\n"))
        }
    }

    private func soundApprovalDetail(_ estimate: AudioAI.Estimate) -> String {
        let seconds = estimate.seconds.map { "\(Format.number($0.rounded(places: 2)))s" } ?? "provider default duration"
        let clamped = estimate.clampedFrom.map { " (clamped from \(Format.number($0.rounded(places: 2)))s)" } ?? ""
        let chain =
            estimate.fallbackChain.isEmpty
            ? "no fallback" : "fallback " + estimate.fallbackChain.joined(separator: " → ")
        return
            "purpose \(estimate.purpose?.rawValue ?? "voice"), \(seconds)\(clamped), up to \(estimate.submissionsAtMost) paid submission(s), \(chain)"
    }

    private func soundGenerateFailure(_ message: String) -> ToolError {
        message.contains("offlineFallback") ? ToolError(message) : ToolError(message + "\n" + AudioAI.offlineFallback)
    }

    private func voiceGenerateTool() -> Tool {
        Tool(
            name: "voice_generate",
            description:
                "Synthesize a voiceover: engine local (free macOS voices, list:true to list) or fal (ElevenLabs, paid). Optionally places as scene audio.",
            schema: schema(
                MCPServer.with(place: [
                    "text": prop("string"),
                    "engine": prop("string", "local (free) or fal", extra: ["enum": ["local", "fal"]]),
                    "voice": prop("string"),
                    "speed": prop("number", "fal 0.7–1.2; local wpm"),
                    "language": prop("string", "ISO code"),
                    "list": prop("boolean", "List local voices"),
                    "name": prop("string"),
                ]))
        ) { [unowned self] a in
            if a["list"]?.bool == true {
                let vs = Speech.voices()
                let byLang = Dictionary(grouping: vs, by: { String($0.language.prefix(2)) })
                return text(
                    byLang.keys.sorted().map { k in "\(k): " + byLang[k]!.map(\.name).joined(separator: ", ") }
                        .joined(separator: "\n"))
            }
            let s = try requireStore()
            let words = try a.str("text")
            if let sid = a["scene"]?.string { _ = try s.scene(sid) }
            var lines: [String]
            let asset: String
            if a["engine"]?.string == "fal" {
                var r = AudioAI.Request(kind: .voice, prompt: words)
                r.voice = a["voice"]?.string
                r.speed = a["speed"]?.double
                r.language = a["language"]?.string
                let provider = try authorized(audioProvider(), operation: "voice_generate")
                let req = r, name = a["name"]?.string
                let res = try blocking { try await AudioAI.generate(req, name: name, store: s, provider: provider) }
                asset = res.asset
                lines = [
                    "asset \(info(asset, store: s)) — voice by \(AudioCatalog.entry(res.model)?.label ?? res.model) (fal.ai, paid)"
                ]
            } else {
                let r = try Speech.write(
                    words, voice: a["voice"]?.string, rate: a["speed"]?.double, name: a["name"]?.string, store: s)
                asset = r.asset
                lines = [
                    "asset \(info(asset, store: s)) — system voice \(r.voice) (free; engine fal for a natural read)"
                ]
            }
            var placement = a
            if placement["role"] == nil { placement["role"] = "voice" }
            lines += try place(asset, placement, store: s, defaultAs: "audio")
            lines.append(
                "To time pictures and sounds to its words: audio_transcribe (the time of every word) or audio_analyze {markers:\"phrases\"} (free: sentence starts)."
            )
            return text(lines.joined(separator: "\n"))
        }
    }
}
