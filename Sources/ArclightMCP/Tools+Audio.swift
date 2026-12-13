import ArclightCore
import Foundation

extension MCPServer {
    var soundLibrary: SoundLibrary { soundLibraryOverride ?? SoundLibrary() }

    func audioProvider() throws -> AudioProvider {
        if let p = audioProviderOverride { return p }
        guard ImageSettings.enabled, let p = KeychainStore.falProvider() else {
            throw ToolError(
                "AI audio needs the user's fal.ai key (Settings ▸ AI). Without it: sound_search (free sounds and music), sound_synth (motion effects) and voice_generate engine local (system voices) all work."
            )
        }
        return p
    }

    static let soundTools: Set<String> = [
        "sound_synth", "sound_search", "sound_import", "sound_generate", "voice_generate",
    ]

    func soundBrief() -> String {
        var s = """
            — Sound rules (shown once; guide("sound") has the rest) —
            You cannot hear: use the measurements each tool prints. Place by level (dB against the voice: effects −6…−12, \
            subtle −15…−20, music −12…−20 or duck 8–12), not by a guessed gain. Real effects exist on clips: lowpass, highpass, \
            reverb + space, pitch, rate, reverse, pan, duck. After every sound edit run mix_check and fix what it lists before \
            answering. A sound that is a matter of taste: make 2–4 candidates and let the user pick by ear (ask_choice stage \
            "sound" in the editor's chat) instead of placing a guess. A word with two readings (lower, noise, longer): ask. \
            Record the user's reactions with sound_notes.
            """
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
        "scene": prop("string", "Scene to put it in (optional; without it the file just lands in assets/)"),
        "at": prop("number", "Scene time (s) where it starts (default 0)"),
        "as": prop(
            "string",
            "sound (a clip at 'at', mixed over everything; default for effects) or audio (the scene's reference track; default for music and voiceover)",
            extra: ["enum": ["sound", "audio"]]),
        "id": prop("string", "Sound clip id (default from the file name)"),
        "gain": prop("number", "Volume 0…4 (1 = as is; effects under music often sit at 0.5–0.8)"),
        "fadeIn": prop("number", "Fade-in (s)"), "fadeOut": prop("number", "Fade-out (s), ends where it stops"),
        "pitch": prop("number", "Pitch shift in semitones, −24…24 (−12 = an octave lower; length unchanged)"),
        "lowpass": prop("number", "Cut everything above this many Hz (softer, darker: 2000–5000 for a velvety sound)"),
        "highpass": prop("number", "Cut everything below this many Hz"),
        "reverb": prop("number", "Reverb 0…1 (0.15–0.35 is plenty)"),
        "space": prop("string", "Reverb space", extra: ["enum": .array(ClipFX.spaces.map { .string($0) })]),
        "pan": prop("number", "Stereo position −1 (left) … 1 (right)"),
        "level": prop(
            "number",
            "Instead of gain: how loud the clip should be against the scene audio, in dB (−9 = 9 dB under the voice or music; without scene audio, against −16 LUFS). The gain is worked out from the file's measured loudness. Effects under a voice: −6…−12; subtle: −15…−20."
        ),
    ]

    static func with(place extra: [String: JSONValue]) -> [String: JSONValue] {
        placeProps.merging(extra) { $1 }
    }

    func place(_ asset: String, _ a: [String: JSONValue], store s: ProjectStore, defaultAs: String) throws -> [String] {
        let measured = try? AudioDescriptors.measure(s.assetsURL.appendingPathComponent(asset))
        let head = measured.map { ["measured: " + $0.line] } ?? []
        guard let sid = a["scene"]?.string else {
            return head + [
                "not placed: add it with scene_apply {\"op\":\"sound\",\"src\":\"\(asset)\",\"offset\":t} or {\"op\":\"scene\",\"audio\":{\"src\":\"\(asset)\"}}"
            ]
        }
        let scene = try s.scene(sid)
        let at = a["at"]?.double ?? 0
        var fields: [String: JSONValue] = ["src": .string(asset)]
        if at != 0 { fields["offset"] = .number(at) }
        for k in [
            "gain", "fadeIn", "fadeOut", "length", "trim", "pitch", "lowpass", "highpass", "reverb", "space", "pan",
        ] { if let v = a[k], v != .null { fields[k] = v } }
        let mode = a["as"]?.string ?? defaultAs
        let refLufs: Double? =
            mode == "audio"
            ? nil
            : scene.audio.flatMap { r in
                guard r.mute != true, let l = Loudness.integrated(file: SceneAudio.url(r, assets: s.assetsURL)),
                    l > -100
                else { return nil }
                return l + 20 * log10(max(r.gain ?? 1, 1e-6))
            }
        if let lv = a["level"]?.double, let m = measured, mode != "audio" {
            let g = pow(10, ((refLufs ?? -16) + lv - m.momentaryMax) / 20)
            fields["gain"] = .number(min(4, max(0, g)).rounded(places: 3))
        }
        let op: JSONValue
        let label: String
        if mode == "audio" {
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
        if let m = measured, mode != "audio" {
            let g = fields["gain"]?.double ?? 1
            let lvl = (m.momentaryMax + 20 * log10(max(g, 1e-6))).rounded(places: 1)
            var l = "level in the mix \(Format.number(lvl)) LUFS at gain \(Format.number(g))"
            if let r = refLufs {
                let d = (lvl - r).rounded(places: 1)
                l +=
                    d >= 0
                    ? ": \(Format.number(d)) dB OVER the scene audio (\(Format.number(r.rounded(places: 1))) LUFS) — too loud for an effect under a voice"
                    : ": \(Format.number(-d)) dB under the scene audio (\(Format.number(r.rounded(places: 1))) LUFS)"
            }
            if g >= 3.99 { l += " (gain is at its limit of 4)" }
            lines.append(l + ". Run mix_check when the sound edits are done.")
        }
        if let info = SceneAudio.info(s.assetsURL.appendingPathComponent(asset)),
            at + info.duration > saved.duration + 0.05,
            mode == "audio"
        {
            lines.append(
                "note: the audio runs \(Format.number(info.duration.rounded(places: 1)))s, the scene \(Format.number(saved.duration))s — it is cut at the scene end (fadeOut softens it), or lengthen the scene"
            )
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
            soundSearchTool(),
            soundImportTool(),
            soundSynthTool(),
            soundGenerateTool(),
            voiceGenerateTool(),
            audioAnalyzeTool(),
            audioTranscribeTool(),
            soundNotesTool(),
            mixCheckTool(),
        ]
    }

    private func soundSearchTool() -> Tool {
        Tool(
            name: "sound_search",
            description:
                "Search free sounds and music on the open web (Openverse: Freesound effects, Jamendo and Wikimedia music; Creative Commons). Free, no key. Defaults to licences that allow commercial use and edits. Search in English with plain words (\"whoosh\", \"glass break\", \"crowd cheer\", \"lofi hip hop\", \"cinematic piano\"). kind sfx = effects, music = tracks. Use max_seconds to keep effects short. Returns ids with title, length, creator and licence; CC BY needs a credit (sound_import writes it to assets/CREDITS.md). For simple motion sounds (whoosh, pop, click, riser, impact) sound_synth is faster and needs no credit.",
            schema: schema(
                [
                    "query": prop("string", "What to find, in English"),
                    "kind": prop(
                        "string", "sfx, music or any (default)", extra: ["enum": ["sfx", "music", "any"]]),
                    "max_seconds": prop("number", "Longest length to accept (s)"),
                    "min_seconds": prop("number", "Shortest length to accept (s)"),
                    "limit": prop("integer", "Results, default 8 (max 20)"),
                    "any_license": prop(
                        "boolean", "Also show non-commercial / no-derivatives licences (only for private projects)"),
                    "measure": prop(
                        "boolean",
                        "Download the first 5 results and measure each (loudness, brightness, attack, tail, tone), so you choose by what they sound like, not by their titles. Slower; use it whenever the character matters."
                    ),
                ], required: ["query"]),
            readOnly: true
        ) { [unowned self] a in
            let q = try a.str("query")
            let kind = SoundLibrary.Kind(rawValue: a["kind"]?.string ?? "any") ?? .any
            let limit = try SafeNumber.int(a["limit"]?.double ?? 8, "limit", in: 1...20)
            let lib = soundLibrary
            let maxS = a["max_seconds"]?.double, minS = a["min_seconds"]?.double
            let commercial = a["any_license"]?.bool != true
            let items = try blocking {
                try await lib.search(
                    q, kind: kind, limit: limit, minSeconds: minS, maxSeconds: maxS, commercial: commercial)
            }
            guard !items.isEmpty else {
                return text(
                    "nothing found for “\(q)”. Try other plain English words, drop the length limits, or make it: sound_synth (motion effects) or sound_generate (anything, fal.ai)."
                )
            }
            var measures: [String: String] = [:]
            if a["measure"]?.bool == true {
                for item in items.prefix(5) {
                    if let d = try? blocking({ try await lib.measure(item) }) { measures[item.id] = d.line }
                }
            }
            return text(
                items.map { $0.line + (measures[$0.id].map { "\n    measured: " + $0 } ?? "") }.joined(
                    separator: "\n")
                    + "\nsound_import {sound: id, scene, at} to use one (free; credits go to assets/CREDITS.md).")
        }
    }

    private func soundImportTool() -> Tool {
        Tool(
            name: "sound_import",
            description:
                "Download a sound from sound_search into assets/ and, with scene, place it: as a sound clip at 'at' (default for effects) or as the scene's reference audio (as:\"audio\", for music). Writes the credit line to assets/CREDITS.md — tell the user when a sound needs a credit (CC BY). length/trim cut a part of a long file.",
            schema: schema(
                MCPServer.with(place: [
                    "sound": prop("string", "Id from sound_search"),
                    "name": prop("string", "File name base (default from the title)"),
                    "trim": prop("number", "Seconds skipped at the start of the file"),
                    "length": prop("number", "Seconds played (default: to the end)"),
                ]), required: ["sound"])
        ) { [unowned self] a in
            let s = try requireStore()
            let id = try a.str("sound")
            guard id.allSatisfy({ $0.isLetter || $0.isNumber || $0 == "-" }) else {
                throw ToolError("'\(id)' isn't a sound id from sound_search")
            }
            if let sid = a["scene"]?.string { _ = try s.scene(sid) }
            let lib = soundLibrary
            let name = a["name"]?.string
            let r = try blocking { try await lib.importSound(id, name: name, store: s) }
            var lines = [
                "asset \(info(r.asset, store: s)) — “\(r.item.title)” from \(r.item.source), \(r.item.licenseName)"
                    + (r.item.needsCredit
                        ? "; credit needed: \(r.item.credit) (saved in assets/CREDITS.md)" : "; no credit needed")
            ]
            let music = (r.item.duration ?? 0) > 30
            lines += try place(r.asset, a, store: s, defaultAs: music ? "audio" : "sound")
            return text(lines.joined(separator: "\n"))
        }
    }

    private func soundSynthTool() -> Tool {
        Tool(
            name: "sound_synth",
            description:
                "Make a motion-graphics sound effect on the device: free, instant, no key, no credit. Presets: "
                + SoundSynth.Preset.allCases.map { "\($0.rawValue) — \($0.about)" }.joined(separator: "; ")
                + ". pitch shifts it in semitones (−24…24: lower = bigger and darker, higher = smaller/lighter); soft 0…1 rounds it off (use it when the user wants gentle, warm, velvety, not harsh); seed gives a different take of noisy ones. Use it for the hits that sell motion: a whoosh on each fast move, a pop when things appear, clicks for UI, a riser into a reveal with an impact on the hit. With scene it is placed as a sound clip at 'at' — line it up with the keyframe it accompanies (a whoosh centred on the move, an impact exactly on the landing frame).",
            schema: schema(
                MCPServer.with(place: [
                    "preset": prop(
                        "string", "Which sound",
                        extra: ["enum": .array(SoundSynth.Preset.allCases.map { .string($0.rawValue) })]),
                    "duration": prop("number", "Seconds (default per preset)"),
                    "pitch": prop("number", "Semitones −24…24, default 0 (lower = bigger, darker)"),
                    "soft": prop(
                        "number",
                        "0…1: round the sound off — slower attack, highs rolled away. 0.4 takes the edge off, 0.8 is muffled and velvety."
                    ),
                    "seed": prop("integer", "Variation, default 1"),
                    "name": prop("string", "File name base (default the preset)"),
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
                "Generate a sound effect or music from a description with AI (fal.ai, the user's key, costs money). kind sfx: any effect — be concrete about source, material, space and length (\"heavy wooden door creaks open slowly in a stone hall\", \"sci-fi UI confirm beep, soft, short\"); duration 0.5–30 s; loop:true for seamless ambience. kind music: describe genre, mood, instruments, tempo and arc (\"uplifting corporate pop, 120 BPM, plucky synths and claps, builds to a big finish\"); duration in seconds (match the scene), instrumental by default. Try sound_search (free) first for common sounds and stock-style music, and sound_synth for basic motion effects. With scene: effects become sound clips at 'at', music the scene audio.",
            schema: schema(
                MCPServer.with(place: [
                    "kind": prop("string", "sfx (default) or music", extra: ["enum": ["sfx", "music"]]),
                    "prompt": prop("string", "What it should sound like"),
                    "duration": prop(
                        "number", "Seconds (default: the model decides; music: the scene length when placing)"),
                    "loop": prop("boolean", "Sfx that loops seamlessly"),
                    "instrumental": prop("boolean", "Music without vocals (default true)"),
                    "model": prop("string", "fal audio model id (default: the catalog's; see image_status)"),
                    "name": prop("string", "File name base (default from the prompt)"),
                ]), required: ["prompt"])
        ) { [unowned self] a in
            let s = try requireStore()
            let kind: AudioAI.Kind = a["kind"]?.string == "music" ? .music : .sfx
            var r = AudioAI.Request(kind: kind, prompt: try a.str("prompt"))
            var scene: Scene?
            if let sid = a["scene"]?.string { scene = try s.scene(sid) }
            r.duration =
                a["duration"]?.double ?? (kind == .music ? scene.map { $0.duration - (a["at"]?.double ?? 0) } : nil)
            if let d = r.duration { r.duration = try SafeNumber.positive(d, "duration", max: 600) }
            r.loop = a["loop"]?.bool == true
            r.instrumental = a["instrumental"]?.bool ?? true
            if let m = a["model"]?.string?.lowercased(), !m.isEmpty {
                guard FalProvider.isModelID(m) else { throw ToolError("model '\(m)' isn't a fal model id") }
                r.model = m
            }
            let provider = try audioProvider()
            let req = r, name = a["name"]?.string
            let res = try blocking { try await AudioAI.generate(req, name: name, store: s, provider: provider) }
            var lines = [
                "asset \(info(res.asset, store: s)) by \(AudioCatalog.entry(res.model)?.label ?? res.model) (fal.ai, paid)"
            ]
            if !res.failed.isEmpty { lines.append("tried first: " + res.failed.joined(separator: "; ")) }
            lines += try place(res.asset, a, store: s, defaultAs: kind == .music ? "audio" : "sound")
            return text(lines.joined(separator: "\n"))
        }
    }

    private func voiceGenerateTool() -> Tool {
        Tool(
            name: "voice_generate",
            description:
                "Speak a voiceover from text. engine local (default): the Mac's system voices — free, offline, good for drafts and timing (list:true shows the voices; Russian: Milena, Yuri; English: Samantha, Daniel…). engine fal: ElevenLabs multilingual (natural, expressive, 29 languages; costs money; voices such as Rachel, Aria, Sarah, Laura, Charlotte, Roger, George, Charlie, Liam, River). Write the text as it should be read (numbers as words where it matters, punctuation for pauses). With scene it becomes the scene's audio (as:\"sound\" for an extra line at 'at'). Then audio_analyze {scene, markers:\"phrases\"} gives you each sentence's time to animate to.",
            schema: schema(
                MCPServer.with(place: [
                    "text": prop("string", "What to say"),
                    "engine": prop("string", "local (default) or fal", extra: ["enum": ["local", "fal"]]),
                    "voice": prop("string", "Voice name (default: picked for the text's language)"),
                    "speed": prop(
                        "number", "fal: 0.7–1.2 (default 1). local: words per minute 80–400 (default ~175)"),
                    "language": prop("string", "fal: ISO 639-1 code, e.g. ru, en"),
                    "list": prop("boolean", "Only list the local system voices"),
                    "name": prop("string", "File name base"),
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
                let provider = try audioProvider()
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
            lines += try place(asset, a, store: s, defaultAs: "audio")
            lines.append(
                "To time pictures and sounds to its words: audio_transcribe (the time of every word) or audio_analyze {markers:\"phrases\"} (free: sentence starts)."
            )
            return text(lines.joined(separator: "\n"))
        }
    }
}
