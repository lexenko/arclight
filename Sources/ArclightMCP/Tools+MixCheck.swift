import ArclightCore
import Foundation

extension MCPServer {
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
            try checkMix(a)
        }
    }

    private func checkMix(_ a: [String: JSONValue]) throws -> [JSONValue] {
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
            return try joinedMixCheck(store: s, arc: arc)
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
        return try sceneMixCheck(a, store: s, arc: arc, sync: sync)
    }

    private func joinedMixCheck(store s: ProjectStore, arc: SoundArc?) throws -> [JSONValue] {
        let scenes = s.orderedScenes
        guard let first = scenes.first else {
            throw ToolError("Joined analysis requires at least one scene")
        }
        let fps = first.fps ?? s.project.fps
        let counts = ProjectTimeline(scenes: scenes, fps: fps).counts
        let mix: Stereo?
        let report: SoundArcCritic.Report?
        if let arc {
            (mix, report) = try SoundArcCritic.joinedAnalysis(
                arc: arc, scenes: scenes, counts: counts, fps: fps, project: s.project, assets: s.assetsURL)
        } else {
            mix = try ProjectSound.exportMix(
                scenes: scenes, counts: counts, fps: fps, project: s.project, assets: s.assetsURL)
            report = nil
        }
        var lines: [String]
        if let mix {
            let level = Loudness.integrated(Loudness.kWeighted(mix))
            let peak = Loudness.truePeak(mix).db
            lines = [String(format: "Joined master %.2fs · %.1f LUFS · %.1f dBTP", mix.duration, level, peak)]
        } else {
            lines = ["Joined mix has no audible clips"]
        }
        if let report { lines.append(report.text) }
        return text(lines.joined(separator: "\n"))
    }

    private func sceneMixCheck(
        _ a: [String: JSONValue], store s: ProjectStore, arc: SoundArc?, sync: SoundSync?
    ) throws -> [JSONValue] {
        if sync != nil, a["omit"] != nil {
            throw ToolError("sync cannot be combined with omit; select audible clips in sync.ids instead")
        }
        let scene = try Self.auditionScene(s.scene(try a.str("scene")), omitting: a["omit"])
        let window = try MixWindow(scene: scene, arguments: a)
        let from = window.from, to = window.to, whole = window.whole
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
        let report = window.report(scene, rendered: rendered)
        var blocks: [JSONValue] = []
        let withPicture = a["picture"]?.bool == true
        if a["image"]?.bool == true || withPicture,
            let image = try mixSheet(scene, rendered: rendered, window: window, picture: withPicture, store: s)
        {
            blocks.append(image)
        }
        let hidden = (scene.sounds ?? []).filter { !scene.includesSound($0) }.compactMap(\.id)
        let arrangement = hidden.isEmpty ? "" : "Excluded by sound intensity: \(hidden.joined(separator:", "))\n"
        let scope = whole ? "" : "Scene-wide levels and whole clips overlapping this range.\n"
        let music = a["omit"] == nil ? arrangementNotes(scene, rendered: rendered, from: from, to: to) : nil
        var output =
            "\(context)\(scene.id) rev \(scene.rev), \(Format.number(from))–\(Format.number(to))s\n"
            + (music.map { $0 + "\n" } ?? "") + arrangement + scope + report.text
            + listeningStatus(scene, project: s.url)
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

    func arrangementNotes(
        _ scene: Scene, rendered: SceneMix.Rendered, from: Double, to: Double
    ) -> String? {
        guard let review = ArrangementReview.inspect(rendered, from: from, to: to) else { return nil }
        var lines = ["Score · listening suggestions (part names are project data)"] + review.observations
        if canListen {
            var args: [String: JSONValue] = [
                "scene": .string(scene.id), "start": .number(review.start), "duration": .number(review.duration),
                "picture": true,
            ]
            if review.compareMusic {
                args["compare"] = true
                args["scope"] = "music"
            } else if let id = review.doubleID {
                args["compare"] = true
                args["omit"] = [.string(id)]
            }
            lines.append("If permitted try audio_listen \(compactJSON(args)) against the same frames.")
        }
        lines.append(
            "Keep deliberate reinforcement. If the line disappears, try an answer in its gaps or change the phrasing before adding another layer. Check the revised mix."
        )
        return lines.joined(separator: "\n")
    }

    private func mixSheet(
        _ scene: Scene, rendered: SceneMix.Rendered, window: MixWindow,
        picture: Bool, store s: ProjectStore
    ) throws -> JSONValue? {
        let from = window.from, to = window.to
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
        let pictures =
            picture
            ? try listeningFrames(AudioSheet.pictureTimes(start: from, duration: part.duration), scene: scene, store: s)
            : []
        let img = try AudioSheet.render(
            part, start: from, lanes: lanes, marks: (scene.markers ?? []).map { ($0.name, $0.t) },
            phrases: phrases, pictures: pictures)
        return ContactSheet.jpeg(img).map(MediaBlock.jpeg)
    }

    var canListen: Bool { tools.contains { $0.name == "audio_listen" } }

    func listeningStatus(_ scene: Scene, project: URL) -> String {
        guard canListen else {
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
}

/// Whole scenes use unbounded reports. Partial batches also
/// leave an unspecified endpoint open for overhanging clips.
struct MixWindow {
    let from: Double
    let to: Double
    let whole: Bool
    private let reportStart: Double?
    private let reportEnd: Double?

    init(scene: Scene, arguments a: [String: JSONValue], batch: Bool = false) throws {
        let start = a["from"]?.double, end = a["to"]?.double
        from = max(0, start ?? 0)
        to = min(scene.duration, end ?? scene.duration)
        guard to > from else {
            throw ToolError(batch ? "Empty analysis range for " + scene.id : "'to' must be after 'from'")
        }
        whole = from <= 0 && to >= scene.duration
        reportStart = whole || (batch && start == nil) ? nil : from
        reportEnd = whole || (batch && end == nil) ? nil : to
    }

    func report(_ scene: Scene, rendered: SceneMix.Rendered) -> MixReport {
        MixReport.make(scene, rendered: rendered, from: reportStart, to: reportEnd)
    }
}
