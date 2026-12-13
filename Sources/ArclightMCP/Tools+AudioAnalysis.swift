import ArclightCore
import Foundation

extension MCPServer {
    func audioAnalyzeTool() -> Tool {
        Tool(
            name: "audio_analyze",
            description:
                "Measure a sound file or a scene's audio — your ears: loudness (LUFS, true peak), character (brightness, where the energy sits, attack, tail, strongest tone) and faults (clicks, clipping, silence at the start), then length, tempo (BPM) and beat times, onsets (every hit or new sound), phrases between pauses (voiceover sentences), the loudest moment and energy per second. Times are scene times when you pass scene (the clip's offset and trim applied), else file times. markers:\"beats\" | \"bars\" (every 4th beat) | \"onsets\" | \"phrases\" also writes them as scene markers (beat-1, bar-1, hit-1, line-1…) so layers can snap and expressions can use marker(\"beat-3\"). Cut animation on beats, land titles on bars or the loudest moment, and start each caption at its phrase.",
            schema: schema(
                [
                    "src": prop("string", "A sound file in assets/ (or use scene)"),
                    "scene": prop("string", "Scene whose audio to analyse"),
                    "sound": prop("string", "With scene: a sound clip id instead of the scene audio"),
                    "markers": prop(
                        "string", "Write markers: beats, bars, onsets or phrases",
                        extra: ["enum": ["beats", "bars", "onsets", "phrases"]]),
                    "max_markers": prop("integer", "At most this many markers (default 48)"),
                    "image": prop(
                        "boolean",
                        "Also return a picture: spectrogram (frequency over time) with a loudness curve under it. Look at it to see where a sound's energy is and when."
                    ),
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
        var r = try AudioAnalysis.analyze(url)
        if let sc = scene {
            r = mapAnalysisToScene(r, ref: ref, scene: sc)
        }
        let stereo = try Stereo.read(url)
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
                blocks.append([
                    "type": "image", "data": .string(jpg.base64EncodedString()), "mimeType": "image/jpeg",
                ])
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
        let applied = try SceneOps.apply(ops, to: sc)
        let saved = try saveValidated(applied.scene, store: s, expectedRev: sc.rev, summary: "\(kind) markers")
        return
            "\nwrote \(picked.count) markers \(prefix)-1…\(prefix)-\(picked.count)\(times.count > picked.count ? " (of \(times.count))" : "") in \(sc.id) (rev \(saved.rev)); use marker(\"\(prefix)-1\") in expressions or snap keys to them"
    }

    func audioTranscribeTool() -> Tool {
        Tool(
            name: "audio_transcribe",
            description:
                "The words of a voiceover with the time each one is spoken (speech-to-text: ElevenLabs Scribe on fal.ai, the user's key, a few cents a minute; a file is transcribed once and then read from the project). Use it whenever something must land on a word or a line — a sound on \"…one step away\", a title when its word is said, captions — instead of guessing from pauses. With scene the times are scene times (the clip's offset and trim applied). find: a word or phrase → just its times. mark: words or phrases to write as scene markers (say-<word>) so keys and sounds can snap to them.",
            schema: schema(
                [
                    "src": prop("string", "A sound file in assets/ (or use scene)"),
                    "scene": prop("string", "Scene whose audio to transcribe"),
                    "sound": prop("string", "With scene: a sound clip id instead of the scene audio"),
                    "language": prop(
                        "string", "Language code when you know it (\"ru\", \"en\"); default: detected"),
                    "find": prop("string", "Only report when this word or phrase is said"),
                    "mark": prop(
                        "array", "Words or phrases to write as markers at the moment they start",
                        extra: ["items": ["type": "string"]]),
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
            let provider = try transcriptProvider()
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
            let applied = try SceneOps.apply(ops, to: sc)
            let saved = try saveValidated(applied.scene, store: s, expectedRev: sc.rev, summary: "word markers")
            out.append("wrote markers \(names.joined(separator: ", ")) in \(sc.id) (rev \(saved.rev))")
        }
        return out
    }

    func soundNotesTool() -> Tool {
        Tool(
            name: "sound_notes",
            description:
                "The project's sound notes: what the user wants it to sound like, kept across chats (.arclight/sound.md). No arguments: read them — do it before any sound job. add: one line after each reaction of the user to a sound — what they liked, rejected and why, levels they settled on, the palette (\"food moment: wants a very low velvety bloop; rejected chime (harsh) and pop (too bright)\"). write: replace all the notes with a tidied version when they get long or contradict each other.",
            schema: schema(
                [
                    "add": prop("string", "One line to add"),
                    "write": prop("string", "The whole notes, replacing what is there (max 4000 characters)"),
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

    func mixCheckTool() -> Tool {
        Tool(
            name: "mix_check",
            description:
                "Check how the scene's sound sits together — do this after every sound edit, before you answer, the way you render frames after a visual edit. You cannot hear; this measures. Renders the whole mix (every clip placed, trimmed, faded) and returns: overall loudness (LUFS) and true peak; for each clip when it sounds, how loud it is, how loud everything else is at that moment and how it compares with the scene audio (voice or music); and the problems found — distortion, a clip louder than the voice, a clip buried or silent, cuts that click, files missing. Plus a picture: spectrogram, loudness curve with the speech phrases shaded, the clips as lanes, markers as lines. Fix the problems and run it again. from/to limit it to a stretch of the scene.",
            schema: schema(
                [
                    "scene": prop("string", "Scene id"),
                    "from": prop("number", "Start of the stretch to check (s, default 0)"),
                    "to": prop("number", "End of the stretch (s, default the scene end)"),
                    "image": prop("boolean", "Return the picture too (default true)"),
                ], required: ["scene"]),
            readOnly: true
        ) { [unowned self] a in
            let s = try requireStore()
            let scene = try s.scene(try a.str("scene"))
            let from = max(0, a["from"]?.double ?? 0)
            let to = min(scene.duration, a["to"]?.double ?? scene.duration)
            guard to > from else { throw ToolError("'to' must be after 'from'") }
            let rendered = SceneMix.render(scene, assets: s.assetsURL)
            guard !rendered.stems.isEmpty else {
                return text(
                    "\(scene.id) has no sound"
                        + (rendered.missing.isEmpty
                            ? "" : " (files not found: \(rendered.missing.joined(separator: ", ")))"))
            }
            let whole = from <= 0 && to >= scene.duration
            let report = MixReport.make(scene, rendered: rendered, from: whole ? nil : from, to: whole ? nil : to)
            var blocks: [JSONValue] = []
            if a["image"]?.bool != false {
                let i0 = Int(from * Stereo.rate), i1 = min(rendered.mix.count, Int(to * Stereo.rate))
                let part = Stereo(l: Array(rendered.mix.l[i0..<i1]), r: Array(rendered.mix.r[i0..<i1]))
                var phrases: [ClosedRange<Double>] = []
                if let ref = rendered.stems.first(where: \.isReference) {
                    let t0 = Double(ref.start) / Stereo.rate
                    phrases = AudioAnalysis.analyze(samples: ref.audio.mono, sampleRate: Stereo.rate).phrases.map {
                        ($0.lowerBound + t0)...($0.upperBound + t0)
                    }
                }
                let lanes = rendered.stems.filter {
                    Double($0.range.upperBound) / Stereo.rate >= from && Double($0.start) / Stereo.rate <= to
                }
                .map {
                    AudioSheet.Lane(
                        label: $0.id, from: Double($0.start) / Stereo.rate,
                        to: Double($0.range.upperBound) / Stereo.rate, highlight: $0.isReference)
                }
                let img = try AudioSheet.render(
                    part, start: from, lanes: lanes, marks: (scene.markers ?? []).map { ($0.name, $0.t) },
                    phrases: phrases)
                if let jpg = ContactSheet.jpeg(img) {
                    blocks.append([
                        "type": "image", "data": .string(jpg.base64EncodedString()), "mimeType": "image/jpeg",
                    ])
                }
            }
            return blocks
                + text("\(scene.id) rev \(scene.rev), \(Format.number(from))–\(Format.number(to))s\n" + report.text)
        }
    }
}
