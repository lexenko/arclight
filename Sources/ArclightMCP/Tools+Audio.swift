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
            let rawSeed = a["seed"]?.double ?? 1
            guard rawSeed.isFinite, let seed = UInt64(exactly: max(0, rawSeed).rounded(.towardZero)) else {
                throw ToolError("seed must be a finite number in the unsigned 64-bit range")
            }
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
