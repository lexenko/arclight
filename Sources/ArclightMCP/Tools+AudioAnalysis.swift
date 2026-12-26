import ArclightCore
import Foundation

extension MCPServer {
    func audioAnalyzeTool() -> Tool {
        Tool(
            name: "audio_analyze",
            description:
                "Measure an audio asset or scene audio (LUFS, peak, brightness, attacks, BPM, beats, onsets, phrases). Optional markers:\"beats\"|\"bars\"|\"onsets\"|\"phrases\" writes scene markers.",
            schema: schema(
                [
                    "src": prop("string", "Asset file"),
                    "scene": prop("string"),
                    "sound": prop("string", "Clip id"),
                    "markers": prop(
                        "string", nil,
                        extra: ["enum": ["beats", "bars", "onsets", "phrases"]]),
                    "max_markers": prop("integer"),
                    "image": prop("boolean", "Spectrogram"),
                ])
        ) { [unowned self] a in
            try handleAudioAnalyze(a)
        }
    }

    private func handleAudioAnalyze(_ a: [String: JSONValue]) throws -> [JSONValue] {
        let s = try requireStore()
        let (ref, scene) = try audioSource(a, store: s)
        let url = SceneAudio.url(ref, assets: s.assetsURL)
        guard FileManager.default.fileExists(atPath: url.path) else {
            throw ToolError("'\(ref.src)' not found in assets/")
        }
        let (analysis, stereo) = try AudioAnalysis.analyzeWithStereo(url)
        var r = analysis
        if let sc = scene {
            r = mapAnalysisToScene(r, ref: ref, scene: sc)
        }
        var out =
            AudioDescriptors.measure(stereo).summary + "\n"
            + (scene != nil ? "times are scene times\n" : "times are file times\n") + r.summary
        var blocks: [JSONValue] = []
        if a["image"]?.bool == true {
            let shift = scene != nil ? (ref.offset ?? 0) - (ref.trim ?? 0) : 0
            let img = try AudioSheet.render(
                stereo, start: shift, marks: (scene?.markers ?? []).map { ($0.name, $0.t) },
                phrases: r.phrases)
            if let jpg = ContactSheet.jpeg(img) {
                blocks.append(MediaBlock.jpeg(jpg))
            }
        }
        if let kind = a["markers"]?.string, let sc = scene {
            let maxN = try SafeNumber.int(a["max_markers"]?.double ?? 48, "max_markers", in: 1...400)
            out += try writeAnalysisMarkers(kind: kind, maxN: maxN, analysis: r, scene: sc, store: s)
        } else if a["markers"] != nil {
            out += "\n(markers need scene)"
        }
        return blocks + text(out)
    }

    private func mapAnalysisToScene(
        _ input: AudioAnalysis, ref: AudioRef, scene sc: Scene
    ) -> AudioAnalysis {
        var r = input
        let shift = (ref.offset ?? 0) - (ref.trim ?? 0)
        let p = SceneAudio.placement(ref, fileDuration: r.duration, sceneDuration: sc.duration)
        let lo = p?.at ?? 0, hi = p.map { $0.at + $0.length } ?? 0
        func map(_ t: Double) -> Double? {
            let v = (t + shift).rounded(places: 3)
            return v >= lo - 1e-6 && v <= hi + 1e-6 ? v : nil
        }
        r.beats = r.beats.compactMap(map)
        r.onsets = r.onsets.compactMap(map)
        r.phrases = r.phrases.compactMap { ph in
            let a = max(lo, ph.lowerBound + shift), b = min(hi, ph.upperBound + shift)
            return b > a ? AudioAnalysis.round2(a)...AudioAnalysis.round2(b) : nil
        }
        r.loudest = (r.loudest + shift).rounded(places: 2)
        return r
    }

    private func writeAnalysisMarkers(
        kind: String, maxN: Int, analysis r: AudioAnalysis, scene sc: Scene, store s: ProjectStore
    ) throws -> String {
        let (prefix, times): (String, [Double]) =
            switch kind {
            case "beats": ("beat", r.beats)
            case "bars": ("bar", stride(from: 0, to: r.beats.count, by: 4).map { r.beats[$0] })
            case "onsets": ("hit", r.onsets)
            default: ("line", r.phrases.map(\.lowerBound))
            }
        guard !times.isEmpty else { return "\nno \(kind) found — no markers written" }
        let picked = Array(times.prefix(maxN))
        var ops: [JSONValue] = (sc.markers ?? []).filter { m in
            m.name.hasPrefix(prefix + "-") && Int(m.name.dropFirst(prefix.count + 1)) != nil
        }.map { ["op": "marker", "name": .string($0.name), "remove": true] }
        ops += picked.enumerated().map { k, t in
            ["op": "marker", "name": .string("\(prefix)-\(k + 1)"), "t": .number(t)]
        }
        let saved = try saveMarkers(ops, in: sc, store: s, summary: "\(kind) markers")
        return
            "\nwrote \(picked.count) markers \(prefix)-1…\(prefix)-\(picked.count)\(times.count > picked.count ? " (of \(times.count))" : "") in \(sc.id) (rev \(saved.rev)); use marker(\"\(prefix)-1\") in expressions or snap keys to them"
    }

    func audioTranscribeTool() -> Tool {
        Tool(
            name: "audio_transcribe",
            description:
                "Word-level voiceover timings via Scribe (fal.ai, paid; cached after first run). Use find or mark to write say-<word> markers.",
            schema: schema(
                [
                    "src": prop("string"),
                    "scene": prop("string"),
                    "sound": prop("string", "Clip id"),
                    "language": prop("string", "ISO code"),
                    "find": prop("string"),
                    "mark": prop("array", nil, extra: ["items": ["type": "string"]]),
                ])
        ) { [unowned self] a in
            try handleAudioTranscribe(a)
        }
    }

    private func handleAudioTranscribe(_ a: [String: JSONValue]) throws -> [JSONValue] {
        let s = try requireStore()
        let (ref, scene) = try audioSource(a, store: s)
        let file = AssetPath.url(ref.src, assets: s.assetsURL)
        guard FileManager.default.fileExists(atPath: file.path) else {
            throw ToolError("'\(ref.src)' not found in assets/")
        }
        let language = a["language"]?.string
        let (t, fresh): (Transcript, Bool)
        if let c = Transcript.cached(file, store: s) {
            (t, fresh) = (c, false)
        } else {
            let provider = try authorized(transcriptProvider(), operation: "audio_transcribe")
            (t, fresh) = try blocking {
                try await Transcript.of(file, language: language, store: s, provider: provider)
            }
        }
        let rate = ref.rate ?? 1
        let shift = scene != nil ? (ref.offset ?? 0) - (ref.trim ?? 0) : 0
        func at(_ x: Double) -> Double { (x / rate + shift).rounded(places: 2) }
        var out = [
            "\(ref.src): \(t.words.count) words" + (t.language.map { ", language \($0)" } ?? "")
                + (fresh ? " (transcribed now, paid)" : " (from the project's saved transcript)")
                + (scene != nil ? "; times are scene times" : "; times are file times")
        ]
        if let q = a["find"]?.string, !q.isEmpty {
            let hits = t.find(q)
            out.append(
                hits.isEmpty
                    ? "“\(q)” is not said. The text: \(t.text)"
                    : "“\(q)”: "
                        + hits.map {
                            "\(Format.number(at($0.lowerBound)))–\(Format.number(at($0.upperBound)))s"
                        }.joined(separator: ", "))
        } else {
            out += formatTranscriptLines(t, scene: scene, at: at)
        }
        if let marks = a["mark"]?.array?.compactMap(\.string), !marks.isEmpty {
            guard let sc = scene else { return text(out.joined(separator: "\n") + "\n(markers need scene)") }
            out += try writeTranscriptMarkers(marks, transcript: t, scene: sc, store: s, at: at)
        }
        return text(out.joined(separator: "\n"))
    }

    private func formatTranscriptLines(_ t: Transcript, scene: Scene?, at: (Double) -> Double) -> [String] {
        var out: [String] = []
        let end = scene?.duration ?? .infinity
        var skipped = 0
        for line in t.lines {
            guard let f = line.first, let l = line.last else { continue }
            if scene != nil, at(l.end) < 0 || at(f.start) > end { skipped += line.count; continue }
            out.append(
                "\(Format.number(at(f.start)))–\(Format.number(at(l.end)))s  " + line.map(\.text).joined(separator: " ")
            )
            out.append("    " + line.map { "\($0.text)@\(Format.number(at($0.start)))" }.joined(separator: " "))
        }
        if skipped > 0 {
            out.append("(\(skipped) more words are said outside this scene; use src for the whole file)")
        }
        return out
    }

    private func writeTranscriptMarkers(
        _ marks: [String], transcript t: Transcript, scene sc: Scene, store s: ProjectStore,
        at: (Double) -> Double
    ) throws -> [String] {
        var out: [String] = []
        var ops: [JSONValue] = []
        var names: [String] = []
        for m in marks {
            guard let hit = t.find(m).first else { out.append("not marked: “\(m)” is not said"); continue }
            let name = "say-" + AudioFiles.slug(m)
            ops.append(["op": "marker", "name": .string(name), "t": .number(at(hit.lowerBound))])
            names.append("\(name)@\(Format.number(at(hit.lowerBound)))")
        }
        if !ops.isEmpty {
            let saved = try saveMarkers(ops, in: sc, store: s, summary: "word markers")
            out.append("wrote markers \(names.joined(separator: ", ")) in \(sc.id) (rev \(saved.rev))")
        }
        return out
    }

    private func saveMarkers(
        _ ops: [JSONValue], in scene: Scene, store: ProjectStore, summary: String
    ) throws -> Scene {
        let applied = try SceneOps.apply(ops, to: scene)
        return try saveValidated(applied.scene, store: store, expectedRev: scene.rev, summary: summary)
    }

    func soundNotesTool() -> Tool {
        Tool(
            name: "sound_notes",
            description: "Read or update persistent project sound taste notes (.arclight/sound.md).",
            schema: schema(
                [
                    "add": prop("string"),
                    "write": prop("string", "Replace all (max 4000 chars)"),
                ])
        ) { [unowned self] a in
            let s = try requireStore()
            if let w = a["write"]?.string {
                try SoundNotes.write(w, project: s.url)
                return text("sound notes replaced:\n" + (SoundNotes.read(s.url) ?? "(empty)"))
            }
            if let line = a["add"]?.string, !line.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                return text("sound notes:\n" + (try SoundNotes.add(line, project: s.url)))
            }
            return text(
                SoundNotes.read(s.url).map { "sound notes:\n" + $0 }
                    ?? "no sound notes yet — add one after the user reacts to a sound (sound_notes {add:\"…\"})")
        }
    }
}
