import ArclightCore
import CoreGraphics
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
            let applied = try SceneOps.apply(ops, to: sc)
            let saved = try saveValidated(applied.scene, store: s, expectedRev: sc.rev, summary: "word markers")
            out.append("wrote markers \(names.joined(separator: ", ")) in \(sc.id) (rev \(saved.rev))")
        }
        return out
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

    func mixCheckTool() -> Tool {
        Tool(
            name: "mix_check",
            description:
                "Render and measure scene audio: post-FX LUFS/peaks, per-clip vs voice balance, speech overlap over the whole clip, clipping/buried/click issues, levels before and after mastering. Optional arc verifies promised music, declared quiet turns and foreground masking risk on rendered PCM. Optional sync:{times:[scene seconds], ids:[audible clip ids], toleranceMs?} measures one-to-one transient attacks in the isolated rendered audio of only those clips (offsets, trims and loop placement included) against exact visual contacts, reporting signed attack minus contact ms, unmatched contacts and extra attacks around the contact series (tolerance plus 0.5s context margin); positive ms means late. It ignores other clips and does not judge ambient sound. See docs/sync-check.md. One scene: full report. scenes:[ids] or [\"*\"]: compact failure-only batch plus cross-scene continuity (full:true for full reports). Run on the assembled mix and after corrections. picture:true aligns frames and sound envelopes. omit compares a temporary mute (single scene).",
            schema: schema(
                [
                    "scene": prop("string"),
                    "scenes": prop(
                        "array", "Batch: scene ids or [\"*\"] for all", extra: ["items": ["type": "string"]]),
                    "from": prop("number", "s"),
                    "to": prop("number", "s"),
                    "joined": prop(
                        "boolean",
                        "Measure the exported timeline including any soundtrack and tails. Use alone (arc allowed)."),
                    "full": prop("boolean", "Batch: full report per scene (default false)"),
                    "picture": prop(
                        "boolean", "Show 8 frame samples aligned to audio. Narrow from/to for precise gestures."),
                    "omit": Self.omitSounds,
                    "image": prop("boolean", "Lane image (default false)"),
                    "arc": prop(
                        "object",
                        "Optional dramatic intent: {music:\"score\"|\"none\", required:[{role,from,to,minActive}], turns:[{marker?,from,to,quiet:\"all\"|\"music\",depthDB}], foreground:[{id,from,to}]}. minActive is the fraction of the interval audible, 0…1 (default 0.6)."
                    ),
                    "sync": prop(
                        "object",
                        "Optional measured sync on one scene: {times:[exact visual contact times in scene seconds, strictly increasing], ids:[audible clip ids], toleranceMs?:1…500 (default 65)}. Isolates only those rendered clips (offsets/trims/loops included), detects transient attacks, matches contacts one-to-one, reports signed attack minus contact ms (+ = late), unmatched contacts and extra attacks in the relevant window [first−max(tolerance,0.5s), last+max(tolerance,0.5s)]. Cannot be combined with joined, scenes or omit."
                    ),
                ]),
            readOnly: true
        ) { [unowned self] a in
            let s = try requireStore()
            let arc: SoundArc? = try {
                guard let value = a["arc"], value != .null else { return nil }
                return try SoundArc(json: value)
            }()
            let sync: SoundSync? = try {
                guard let value = a["sync"], value != .null else { return nil }
                return try SoundSync(json: value)
            }()
            if a["joined"]?.bool == true {
                guard sync == nil else {
                    throw ToolError("sync needs a single scene and cannot be combined with joined")
                }
                guard a.keys.allSatisfy({ $0 == "joined" || $0 == "arc" }) else {
                    throw ToolError("Use joined (with optional arc) alone for the full timeline")
                }
                let scenes = s.orderedScenes
                guard let first = scenes.first else {
                    throw ToolError("Joined analysis requires at least one scene")
                }
                let fps = first.fps ?? s.project.fps
                let counts = scenes.map { max(1, Int(($0.duration * fps).rounded(.up))) }
                var lines: [String]
                if let mix = try ProjectSound.exportMix(
                    scenes: scenes, counts: counts, fps: fps, project: s.project, assets: s.assetsURL)
                {
                    let level = Loudness.integrated(Loudness.kWeighted(mix))
                    let peak = Loudness.truePeak(mix).db
                    lines = [String(format: "Joined master %.2fs · %.1f LUFS · %.1f dBTP", mix.duration, level, peak)]
                } else {
                    lines = ["Joined mix has no audible clips"]
                }
                if let arc {
                    let report = try SoundArcCritic.evaluateJoined(
                        arc: arc, scenes: scenes, counts: counts, fps: fps, project: s.project, assets: s.assetsURL)
                    lines.append(report.text)
                }
                return text(lines.joined(separator: "\n"))
            }
            if let list = a["scenes"]?.array?.compactMap(\.string) {
                guard a["scene"] == nil else { throw ToolError("Use scene or scenes") }
                guard a["image"]?.bool != true, a["picture"]?.bool != true, a["omit"] == nil else {
                    throw ToolError("image, picture and omit need a single scene")
                }
                guard arc == nil else { throw ToolError("arc needs a single scene or joined:true") }
                guard sync == nil else {
                    throw ToolError("sync needs a single scene and cannot be combined with scenes")
                }
                return try mixCheckBatch(list, a: a, store: s)
            }
            if sync != nil, a["omit"] != nil {
                throw ToolError("sync cannot be combined with omit; select audible clips in sync.ids instead")
            }
            let scene = try Self.auditionScene(s.scene(try a.str("scene")), omitting: a["omit"])
            let from = max(0, a["from"]?.double ?? 0)
            let to = min(scene.duration, a["to"]?.double ?? scene.duration)
            guard to > from else { throw ToolError("'to' must be after 'from'") }
            let rendered = SceneMix.render(scene, assets: s.assetsURL)
            let syncReport: SoundSyncReport? = try sync.map {
                try SoundSyncMeasure.evaluate($0, scene: scene, rendered: rendered, assets: s.assetsURL)
            }
            let context = a["omit"] == nil ? "" : "Temporary mute comparison. "
            guard !rendered.stems.isEmpty else {
                var message =
                    "\(context)\(scene.id) has no sound"
                    + (rendered.missing.isEmpty
                        ? "" : " (files not found: \(rendered.missing.joined(separator: ", ")))")
                if let arc {
                    message +=
                        "\n"
                        + SoundArcCritic.evaluate(arc: arc, scene: scene, rendered: rendered, assets: s.assetsURL).text
                }
                return text(message)
            }
            let whole = from <= 0 && to >= scene.duration
            let report = MixReport.make(scene, rendered: rendered, from: whole ? nil : from, to: whole ? nil : to)
            var blocks: [JSONValue] = []
            let withPicture = a["picture"]?.bool == true
            if a["image"]?.bool == true || withPicture {
                let i0 = Int(from * Stereo.rate), i1 = min(rendered.mix.count, Int(to * Stereo.rate))
                guard i1 > i0 else { throw ToolError("Select at least one audio sample.") }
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
                .map(AudioSheet.Lane.init(stem:))
                var pictures: [CGImage] = []
                if withPicture {
                    let renderer = try renderer()
                    let (w, h) = s.project.size(for: scene)
                    let scale = min(1, 320.0 / Double(max(w, h)))
                    for index in 0..<8 {
                        let time = from + part.duration * (Double(index) + 0.5) / 8
                        pictures.append(
                            try renderer.image(
                                scene: scene, project: s.project, assets: s.assetsURL, time: time, scale: scale))
                    }
                }
                let img = try AudioSheet.render(
                    part, start: from, lanes: lanes, marks: (scene.markers ?? []).map { ($0.name, $0.t) },
                    phrases: phrases, pictures: pictures)
                if let jpg = ContactSheet.jpeg(img) {
                    blocks.append([
                        "type": "image", "data": .string(jpg.base64EncodedString()), "mimeType": "image/jpeg",
                    ])
                }
            }
            let hidden = (scene.sounds ?? []).filter { !scene.includesSound($0) }.compactMap(\.id)
            let arrangement = hidden.isEmpty ? "" : "Excluded by sound intensity: \(hidden.joined(separator:", "))\n"
            let scope = whole ? "" : "Scene-wide levels and whole clips overlapping this range.\n"
            var output =
                "\(context)\(scene.id) rev \(scene.rev), \(Format.number(from))–\(Format.number(to))s\n"
                + arrangement + scope + report.text + listeningStatus(scene, project: s.url)
            if let arc {
                output +=
                    "\n" + SoundArcCritic.evaluate(arc: arc, scene: scene, rendered: rendered, assets: s.assetsURL).text
            }
            if whole, let passage = ScorePassage.review(scene, fps: scene.fps ?? s.project.fps, rendered: rendered) {
                output += "\n" + passage.text
            }
            if let syncReport { output += "\n" + syncReport.text }
            return blocks + text(output)
        }
    }

    func listeningStatus(_ scene: Scene, project: URL) -> String {
        guard tools.contains(where: { $0.name == "audio_listen" }) else {
            return "\nMeasurements only. This connection cannot audition audio."
        }
        if let last = lastMixAudition, last.project == project, last.scene == scene.id {
            if last.rev == scene.rev {
                let context = last.withPicture ? "with picture" : "audio only"
                return "\nLatest scene mix returned to this client at rev \(last.rev): \(last.ranges) (\(context))."
            }
            return
                "\nLast scene mix returned at rev \(last.rev), before this edit. Recheck changed moments with scope mix if permitted."
        }
        return
            "\nMeasurements only. No complete-mix excerpt returned for this scene here. If permitted use audio_listen scope mix. Foley solo excludes printed parts."
    }

    private func batchScenes(_ list: [String], store s: ProjectStore) throws -> [Scene] {
        let ids = list.contains("*") ? s.orderedScenes.map(\.id) : list
        guard !ids.isEmpty else { throw ToolError("no scenes to check") }
        var seen = Set<String>()
        return try ids.filter { seen.insert($0).inserted }.map { try s.scene($0) }
    }

    private struct SceneCheck {
        var scene: Scene
        var missing: [String]
        var report: MixReport?
    }

    private func checkScenes(
        _ scenes: [Scene], store s: ProjectStore, from: Double?, to: Double?
    ) -> [SceneCheck] {
        scenes.map { sc in
            let rendered = SceneMix.render(sc, assets: s.assetsURL)
            guard !rendered.stems.isEmpty else { return SceneCheck(scene: sc, missing: rendered.missing, report: nil) }
            let f = from.map { max(0, $0) }, t = to.map { min(sc.duration, $0) }
            let whole = (f ?? 0) <= 0 && (t ?? sc.duration) >= sc.duration
            let report = MixReport.make(sc, rendered: rendered, from: whole ? nil : f, to: whole ? nil : t)
            return SceneCheck(scene: sc, missing: rendered.missing, report: report)
        }
    }

    private func mixCheckBatch(
        _ list: [String], a: [String: JSONValue], store s: ProjectStore
    ) throws -> [JSONValue] {
        let scenes = try batchScenes(list, store: s)
        for scene in scenes {
            guard min(scene.duration, a["to"]?.double ?? scene.duration) > max(0, a["from"]?.double ?? 0)
            else { throw ToolError("Empty analysis range for " + scene.id) }
        }
        let checks = checkScenes(scenes, store: s, from: a["from"]?.double, to: a["to"]?.double)
        let full = a["full"]?.bool == true
        var lines: [String] = []
        var clean: [String] = []
        var failed = 0
        for c in checks {
            guard let report = c.report else {
                if c.missing.isEmpty {
                    clean.append(c.scene.id)
                } else {
                    failed += 1
                    lines.append(
                        "\(c.scene.id): ! files not found: \(c.missing.joined(separator: ", "))")
                }
                continue
            }
            if report.warnings.isEmpty {
                clean.append(c.scene.id)
                if full { lines.append("\(c.scene.id) rev \(c.scene.rev):\n" + report.text) }
                continue
            }
            failed += 1
            if full {
                lines.append("\(c.scene.id) rev \(c.scene.rev):\n" + report.text)
            } else {
                lines.append(
                    "\(c.scene.id) rev \(c.scene.rev):\n" + report.warnings.map { "  ! " + $0 }.joined(separator: "\n"))
            }
        }
        var out = ["mix_check \(checks.count) scenes — \(failed) with problems, \(clean.count) clean"]
        out += lines
        if !clean.isEmpty { out.append("clean: " + clean.joined(separator: ", ")) }
        let cross = SoundAudit.crossScene(scenes, assets: s.assetsURL)
        if !cross.isEmpty { out.append("across scenes:\n" + cross.map { "  ! " + $0 }.joined(separator: "\n")) }
        return text(out.joined(separator: "\n"))
    }

    func audioAuditTool() -> Tool {
        Tool(
            name: "audio_audit",
            description:
                "Compact deterministic audit of sound across scenes: cue fit (level vs voice, speech overlap, ducking, event markers), repeated cues and endings, extreme pitch/rate, clipping. Measurements only — it cannot listen; confirm taste by ear (ask_choice stage \"sound\"). Defaults to all scenes.",
            schema: schema(
                [
                    "scene": prop("string", "One scene"),
                    "scenes": prop("array", "Scene ids or [\"*\"]", extra: ["items": ["type": "string"]]),
                ]),
            readOnly: true
        ) { [unowned self] a in
            let s = try requireStore()
            let scenes: [Scene]
            if let list = a["scenes"]?.array?.compactMap(\.string) {
                scenes = try batchScenes(list, store: s)
            } else if let sid = a["scene"]?.string {
                scenes = [try s.scene(sid)]
            } else {
                scenes = s.orderedScenes
            }
            guard !scenes.isEmpty else { return text("audio_audit: no scenes") }
            let checks = checkScenes(scenes, store: s, from: nil, to: nil)
            var lines = [
                "audio_audit \(scenes.count) scenes — deterministic measurements, not a listening pass; confirm taste by ear"
            ]
            var clean: [String] = []
            var failed = 0
            for c in checks {
                var warnings = c.report?.warnings ?? []
                if c.report == nil {
                    warnings += c.missing.map { "'\($0)' not found in assets/ — it is silent" }
                }
                let advice = c.report.map { SoundAudit.cueNotes(c.scene, report: $0) } ?? []
                if warnings.isEmpty { clean.append(c.scene.id) } else { failed += 1 }
                if warnings.isEmpty && advice.isEmpty { continue }
                var block = "\(c.scene.id) rev \(c.scene.rev):"
                block += warnings.map { "\n  ! " + $0 }.joined()
                block += advice.map { "\n  ? " + $0 }.joined()
                lines.append(block)
            }
            let cross = SoundAudit.crossScene(scenes, assets: s.assetsURL)
            if !cross.isEmpty { lines.append("across scenes:\n" + cross.map { "  ! " + $0 }.joined(separator: "\n")) }
            if !clean.isEmpty { lines.append("clean: " + clean.joined(separator: ", ")) }
            if failed == 0 && cross.isEmpty { lines.append("no problems measured") }
            return text(lines.joined(separator: "\n"))
        }
    }
}
