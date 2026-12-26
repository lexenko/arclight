import ArclightCore
import Foundation

extension MCPServer {
    func soundSketchTool() -> Tool {
        let parts = prop(
            "array",
            "1–4 bundled parts, each with voice and notes or texture. Times relative to the start of the excerpt.",
            extra: ["minItems": 1, "maxItems": 4, "items": schema(Self.performanceFields, required: ["voice"])])
        return Tool(
            name: "sound_sketch",
            description:
                "Compare two performances against the same silent frames before scoring. Level-matched A then B with a quarter second gap. Returns timing and envelopes, plus a WAV if audio_listen is available. No edits or project audio.",
            schema: schema(
                [
                    "scene": prop("string"), "start": prop("number", "Scene seconds"),
                    "duration": prop("number", "Length of each reading, 0.5–7 seconds"),
                    "a": parts, "b": parts,
                ], required: ["scene", "start", "duration", "a", "b"]), readOnly: true
        ) { [unowned self] args in
            let store = try requireStore()
            let scene = try store.scene(args.str("scene"))
            guard case .number(let start) = args["start"], case .number(let duration) = args["duration"],
                start >= 0, (0.5...7).contains(duration), start + duration <= scene.duration + 1e-8
            else { throw ToolError("Choose 0.5–7 seconds within the scene.") }
            let a = try ListeningPass(args["a"], duration: duration)
            let b = try ListeningPass(args["b"], duration: duration)
            return try comparison(
                a, b, scene: scene, store: store, start: start, title: "Sketches only. No project audio, no edits.")
        }
    }

    // Print a bundled instrument in an isolated temporary directory. Never create an
    // asset, a revision, or a persistent FX cache entry just to audition a different take.
    static func alternateTake(_ request: JSONValue, in scene: Scene) throws -> (id: String, processed: Stereo) {
        guard let fields = request.object, fields.count == 2, case .string(let id) = fields["id"], !id.isEmpty,
            case .string(let voice) = fields["voice"], !voice.isEmpty,
            let ref = scene.sound(id), ref.mute != true, scene.includesSound(ref),
            let saved = ref.phrase, saved.voice != voice
        else { throw ToolError("Recast needs a playing phrase id and a different bundled voice.") }
        let phrase = saved.revoiced(voice)
        guard phrase.instrument.pitched == saved.instrument.pitched else {
            throw ToolError("Keep MIDI pitches on pitched instruments and relative hits on percussion or Foley.")
        }
        let audio = try phrase.render(available: scene.duration - (ref.offset ?? 0))
        let fm = FileManager.default
        let folder = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try fm.createDirectory(at: folder, withIntermediateDirectories: false)
        defer { try? fm.removeItem(at: folder) }
        let file = folder.appendingPathComponent("part.wav")
        try SceneMix.write(audio, to: file)
        if let fx = ClipFX(ref) {
            let out = folder.appendingPathComponent("processed.caf")
            try fx.render(file, to: out)
            return (id, try Stereo.read(out))
        }
        return (id, try Stereo.read(file))
    }

    func compareMix(
        _ scene: Scene, store: ProjectStore, start: Double, duration: Double, omitting ids: JSONValue?,
        recast: JSONValue?, picture: Bool
    ) throws -> [JSONValue] {
        guard start >= 0, (0.5...7).contains(duration), start + duration <= scene.duration + 1e-8 else {
            throw ToolError("Compare 0.5–7 seconds inside the scene.")
        }
        let alternative = try Self.auditionScene(scene, omitting: ids)
        try AudioReviewPreparer.validateSceneSources(scene, store: store)
        let take = try recast.map { try Self.alternateTake($0, in: scene) }
        let first = Int((start * Stereo.rate).rounded())
        let last = Int(((start + duration) * Stereo.rate).rounded())
        func passage(_ version: Scene, audition: (id: String, processed: Stereo)? = nil) throws -> ListeningPass {
            let mix = try AudioReviewPreparer.sceneMaster(version, assets: store.assetsURL, audition: audition)
            guard first >= 0, last <= mix.count else { throw ToolError("Invalid comparison range.") }
            let cut = Stereo(l: Array(mix.l[first..<last]), r: Array(mix.r[first..<last]))
            return try ListeningPass(samples: cut.mono)
        }
        let a = try passage(scene)
        let b = try passage(alternative, audition: take)
        guard a.samples != b.samples else {
            throw ToolError("No difference in this mono passage. Check the selected layers and time range.")
        }
        let change = recast.map { "recast \(compactJSON($0))" } ?? "muted \(compactJSON(ids ?? .null))"
        let title =
            "Scene \(scene.id) rev \(scene.rev) · \(Format.number(start))–\(Format.number(start+duration))s twice. A full mix, B \(change). Matched for comparison only."
        let blocks = try comparison(a, b, scene: scene, store: store, start: start, title: title, picture: picture)
        try authorizeListening(scene, store: store, detail: title)
        return blocks
    }

    private func comparison(
        _ a: ListeningPass, _ b: ListeningPass, scene: Scene, store: ProjectStore, start: Double, title: String,
        picture: Bool = true
    ) throws -> [JSONValue] {
        let duration = Double(a.samples.count) / Stereo.rate
        let target = min(-20, a.headroomTarget, b.headroomTarget)
        let first = a.matched(to: target)
        let second = b.matched(to: target)
        let offset = Double(first.count) / Stereo.rate + 0.25
        let count = 12
        let listen = tools.contains { $0.name == "audio_listen" }
        let mode =
            listen
            ? "Mono WAV A at 0s, B at \(Format.number(offset))s."
                + (picture ? " Frame labels give scene and WAV times." : "")
            : "Timing and measurements only. Audio unavailable."
        var blocks = text(
            """
            \(mode) \(title) Peak dBFS per interval after matching:
            A \(ListeningPass.envelope(first, count: count))
            B \(ListeningPass.envelope(second, count: count))
            """)
        if picture {
            let times = (0..<count).map { (Double($0) + 0.5) * duration / Double(count) }
            let renderer = try renderer()
            let (w, h) = store.project.size(for: scene)
            let scale = min(1, 320.0 / Double(max(w, h)))
            let pictures = try times.map {
                try renderer.image(
                    scene: scene, project: store.project, assets: store.assetsURL, time: start + $0, scale: scale)
            }
            let labels = times.map {
                listen
                    ? String(format: "%.2fs · A %.2f B %.2f", start + $0, $0, offset + $0)
                    : String(format: "%.2fs · local %.2f", start + $0, $0)
            }
            let sheet = try ContactSheet.tile(pictures, labels: labels)
            guard let jpeg = ContactSheet.jpeg(sheet) else { throw ToolError("Could not encode sketch frames.") }
            blocks.append(["type": "image", "mimeType": "image/jpeg", "data": .string(jpeg.base64EncodedString())])
        }
        if listen {
            let samples = first + [Float](repeating: 0, count: Int(Stereo.rate / 4)) + second
            let reel = Stereo(l: samples, r: samples)
            let clip = try AudioReviewPreparer.excerpt(reel, label: "Comparison", start: 0, duration: reel.duration)
            blocks.append([
                "type": "audio", "mimeType": "audio/wav", "data": .string(clip.wav.base64EncodedString()),
            ])
        }
        return blocks
    }
}

// Match what the model can hear (mono), without compression or changing the score.
private struct ListeningPass {
    let samples: [Float]
    let loudness: Double
    let headroomTarget: Double

    init(_ value: JSONValue?, duration: Double) throws {
        guard let parts = value?.array, (1...4).contains(parts.count) else {
            throw ToolError("Use 1–4 parts per sketch.")
        }
        var mix = [Float](repeating: 0, count: Int((duration * Stereo.rate).rounded()))
        for part in parts {
            guard let fields = part.object, Set(fields.keys).isSubset(of: MCPServer.performanceFields.keys),
                case .string = fields["voice"]
            else { throw ToolError("Use only bundled voice, notes and optional bpm, or voice and texture.") }
            let phrase = try MCPServer.performance(fields)
            let signal = try phrase.render(available: duration).mono
            for i in 0..<min(signal.count, mix.count) { mix[i] += signal[i] }
        }
        try self.init(samples: mix)
    }

    init(samples signal: [Float]) throws {
        var mix = signal
        let fade = min(mix.count / 2, Int(0.005 * Stereo.rate))
        for i in 0..<fade {
            mix[i] *= Float(i) / Float(fade)
            mix[mix.count - 1 - i] *= Float(i) / Float(fade)
        }
        samples = mix
        loudness = Loudness.integrated(Loudness.kWeighted(Stereo(l: mix, r: mix)))
        guard loudness > -70, let peak = mix.lazy.map(abs).max(), peak > 0 else {
            throw ToolError("Pass too quiet to match. Compare another layer or passage.")
        }
        headroomTarget = loudness - 1 - 20 * log10(Double(peak))
    }

    func matched(to target: Double) -> [Float] {
        let gain = Float(pow(10, (target - loudness) / 20))
        return samples.map { $0 * gain }
    }

    static func envelope(_ signal: [Float], count: Int) -> String {
        (0..<count).map { i in
            let range = (i * signal.count / count)..<((i + 1) * signal.count / count)
            let peak = signal[range].lazy.map(abs).max() ?? 0
            return peak < 0.0001 ? "–" : String(Int((20 * log10(peak)).rounded()))
        }.joined(separator: " ")
    }
}
