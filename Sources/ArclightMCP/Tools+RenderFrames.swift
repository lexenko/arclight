import ArclightCore
import CoreGraphics
import Foundation

extension MCPServer {
    private static let singleSheetLimit = 9

    func renderFramesTool() -> Tool {
        Tool(
            name: "render_frames",
            description:
                "Render labelled contact sheets and critic errors. Stills show poses and timing, but cannot verify real-time playback or diagnose dropped frames. Single scene: "
                + "{scene, times, scale} (default first and last frames plus interior poses at scale 0.25, up to \(Self.singleSheetLimit) frames). Cross-scene: "
                + "{shots:[{scene, times}]} (<=\(ContactSheet.maxScenes) scenes, <=\(ContactSheet.maxFrames) frames). "
                + "Pixel inspection: add region:[x,y,w,h] or focus:nodeId for a native 1:1 lossless PNG crop "
                + "(uncaptioned, bounded). The returned sheet's long edge is capped at \(ContactSheet.maxReturnEdge); "
                + "save writes the full-resolution PNG.",
            schema: schema([
                "scene": prop("string", "Scene id (single-scene form)"),
                "times": prop("array", "s", extra: ["items": ["type": "number"]]),
                "shots": prop(
                    "array", "Cross-scene: [{scene, times}]",
                    extra: [
                        "items": [
                            "type": "object",
                            "properties": [
                                "scene": prop("string"),
                                "times": prop("array", "s", extra: ["items": ["type": "number"]]),
                            ],
                            "required": ["scene"],
                        ]
                    ]),
                "around": prop(
                    "number",
                    "Single scene only. Seconds to inspect at native scene fps with up to two frames either side. Replaces time/times."
                ),
                "values": prop(
                    "boolean",
                    "Include a small grayscale sheet for value and silhouette. Automatic for chat draft comparisons and sequences."
                ),
                "scale": prop("number", "0.25 (sheet scale; ignored for region/focus)"),
                "save": prop("string", "PNG path (full resolution)"),
                "region": prop("array", "Native 1:1 crop [x,y,w,h] in canvas px", extra: ["items": ["type": "number"]]),
                "focus": prop(
                    "string",
                    "Native 1:1 crop around a 2D node or group. Large objects show the center, up to \(ContactSheet.maxInspectionEdge) px per side."
                ),
                "time": prop("number", "Single second for a scene or detail crop. For a sequence use times."),
            ]), readOnly: true
        ) { [unowned self] a in
            let s = try requireStore()
            let r = try renderer()
            if a["around"] != nil, ["shots", "time", "times", "region", "focus"].contains(where: { a[$0] != nil }) {
                throw ToolError("Use around with scene alone, without shots, times, time or crops.")
            }
            if a["region"] != nil || a["focus"] != nil {
                if a["values"]?.bool == true { throw ToolError("Value studies require full frames.") }
                return try renderPixelInspection(a, store: s, renderer: r)
            }
            if let shots = a["shots"]?.array {
                return try renderCrossSceneSheet(shots, a, store: s, renderer: r)
            }
            return try renderSingleSceneSheet(a, store: s, renderer: r)
        }
    }

    /// Sample the same frame grid as a single-scene export. Never pad the ends with duplicate poses.
    static func contactTimes(around seconds: Double? = nil, duration: Double, fps: Double) throws -> [Double] {
        guard let count = Int(exactly: (duration * fps).rounded(.up)), count > 0, fps > 0 else {
            throw ToolError("Invalid duration or frame rate")
        }
        let last = count - 1
        guard let seconds else {
            // Keep the four-frame budget, but catch stray artwork at either edit boundary.
            if count <= 4 { return (0..<count).map { Double($0) / fps } }
            let third = Int((Double(last) / 3).rounded())
            return [0, third, last - third, last].map { Double($0) / fps }
        }
        guard seconds >= 0, seconds <= duration else {
            throw ToolError("around requires a time within the scene")
        }
        let center = min(last, Int((seconds * fps).rounded()))
        return (max(0, center - 2)...min(last, center + 2)).map { Double($0) / fps }
    }

    private func sheetScale(_ a: [String: JSONValue]) -> Double {
        min(max(a["scale"]?.double ?? 0.25, 0.05), 1)
    }

    private func criticCaption(
        _ scene: Scene, store s: ProjectStore, renderer r: Renderer, frames: [(Double, CGImage)]
    ) -> String {
        let issues = SceneCritic.analyze(
            scene, project: s.project, expr: r.evaluator.expr, assets: s.assetsURL, frames: frames)
        let errs = issues.filter { $0.severity == .error }
        let warnings = issues.filter {
            $0.severity == .warning && $0.node.flatMap { scene.node($0) }?.type == "image"
        }
        func summary(_ title: String, _ group: [SceneIssue]) -> String {
            guard !group.isEmpty else { return "" }
            return "\n\(title) (\(group.count)): " + group.prefix(4).map(\.line).joined(separator: " | ")
        }
        let other = issues.filter { $0.severity == .warning && !warnings.contains($0) }
        var out =
            summary("image warnings", warnings)
            + summary("visual warnings", other)
            + summary("critic errors", errs)
        if chat && scene.isDraft, let hint = DraftImages.compositionHint(frames.map({ $0.1 })) {
            out += "\n\(scene.id): " + hint
        }
        return out
    }

    private func sheetReturn(
        _ img: CGImage, caption: String, study: Data? = nil, save: String?, store s: ProjectStore
    ) throws
        -> [JSONValue]
    {
        if let path = save { try ImageFile.exportPNG(img, to: outputURL(path, in: s)) }
        let returned = ContactSheet.downscaled(img, maxEdge: ContactSheet.maxReturnEdge)
        guard let jpg = ContactSheet.jpeg(returned) else { throw ToolError("encode failed") }
        var content = [MediaBlock.jpeg(jpg)]
        if let study { content.append(MediaBlock.jpeg(study)) }
        let legend = study == nil ? "" : "\nSecond image: small unlabelled grayscale studies in the same order."
        content.append(["type": "text", "text": .string(caption + legend)])
        return content
    }

    private struct Shot {
        let scene: Scene
        let samples: [(Double, CGImage)]
        let remaining: ArraySlice<Double>

        var times: [Double] { samples.map(\.0) }
        var heading: String {
            let at = times.map { String(format: "%g", $0) }.joined(separator: ", ")
            return "\(scene.id) rev \(scene.rev) at t=\(at)"
        }
    }

    private func renderShot(
        _ scene: Scene, times requested: [Double], limit: Int, scale: Double,
        store: ProjectStore, renderer: Renderer
    ) throws -> Shot {
        let times =
            requested.isEmpty
            ? try Self.contactTimes(duration: scene.duration, fps: scene.fps ?? store.project.fps)
            : requested
        let samples = try times.prefix(limit).map { time in
            (
                time,
                try renderer.image(
                    scene: scene, project: store.project, assets: store.assetsURL, time: time, scale: scale)
            )
        }
        return Shot(scene: scene, samples: samples, remaining: times.dropFirst(limit))
    }

    private func renderSingleSceneSheet(
        _ a: [String: JSONValue], store s: ProjectStore, renderer r: Renderer
    ) throws
        -> [JSONValue]
    {
        let scene = try s.scene(try a.str("scene"))
        var times = a["times"]?.doubles ?? a["time"]?.double.map { [$0] } ?? []
        if let around = a["around"] {
            guard let seconds = around.double else { throw ToolError("around requires seconds") }
            times = try Self.contactTimes(around: seconds, duration: scene.duration, fps: scene.fps ?? s.project.fps)
        }
        let shot = try renderShot(
            scene, times: times, limit: Self.singleSheetLimit, scale: sheetScale(a), store: s, renderer: r)
        let samples = shot.samples, remaining = shot.remaining
        times = shot.times
        let img = try ContactSheet.tile(
            samples.map { $0.1 }, labels: times.map { String(format: a["around"] == nil ? "t=%.2fs" : "t=%.4fs", $0) })
        var caption = shot.heading
        if !remaining.isEmpty {
            let next = remaining.prefix(Self.singleSheetLimit).map { String(format: "%g", $0) }.joined(separator: ", ")
            caption +=
                "\n\(remaining.count) frames omitted (budget \(Self.singleSheetLimit)). Render next with times=[\(next)]."
        }
        caption += criticCaption(scene, store: s, renderer: r, frames: samples)
        if chat && scene.isDraft {
            caption += "\n" + (samples.count > 1 ? ArtDirection.sequenceReview : ArtDirection.stillReview)
        }
        let values = a["values"]?.bool ?? (chat && scene.isDraft && samples.count >= 3)
        let study = values ? try DraftImages.valueStudy(samples.map { $0.1 }) : nil
        let result = try sheetReturn(img, caption: caption, study: study, save: a["save"]?.string, store: s)
        recordPreview(scene, times: times)
        let totalFrames = max(1, Int(ceil(scene.duration * (scene.fps ?? s.project.fps))))
        if times.count >= 4 || times.count >= totalFrames {
            reviewedScenes.insert(scene.id)
        }
        return result
    }

    private func renderCrossSceneSheet(
        _ shots: [JSONValue], _ a: [String: JSONValue], store s: ProjectStore, renderer r: Renderer
    ) throws -> [JSONValue] {
        guard !shots.isEmpty else { throw ToolError("shots is empty — pass [{scene, times}]") }
        guard shots.count <= ContactSheet.maxScenes else {
            throw ToolError(
                "too many scenes (\(shots.count)); render_frames accepts at most \(ContactSheet.maxScenes) per sheet — split into multiple calls"
            )
        }
        let scale = sheetScale(a)
        var frames: [CGImage] = [], labels: [String] = [], header: [String] = []
        var samples: [String: [(Double, CGImage)]] = [:]
        var rendered: [String: Scene] = [:]
        var omitted = 0
        for shot in shots {
            guard let o = shot.object, let id = o["scene"]?.string, !id.isEmpty else {
                throw ToolError("each shot needs a scene id")
            }
            let scene = try rendered[id] ?? s.scene(id)
            rendered[id] = scene
            let shot = try renderShot(
                scene, times: o["times"]?.doubles ?? [], limit: ContactSheet.maxFrames - frames.count, scale: scale,
                store: s, renderer: r)
            omitted += shot.remaining.count
            if !shot.samples.isEmpty { header.append(shot.heading) }
            for (time, image) in shot.samples {
                frames.append(image)
                samples[id, default: []].append((time, image))
                labels.append("\(id) t=\(String(format: "%.2f", time))s")
            }
        }
        guard !frames.isEmpty else { throw ToolError("no frames to render") }
        let img = try ContactSheet.tile(frames, labels: labels)
        var caption = header.joined(separator: "\n")
        if omitted > 0 { caption += "\n… \(omitted) more frames omitted (budget \(ContactSheet.maxFrames))" }
        var largestDraft = 0
        for id in samples.keys.sorted() {
            if let scene = rendered[id], let frames = samples[id] {
                caption += criticCaption(scene, store: s, renderer: r, frames: frames)
                if chat && scene.isDraft { largestDraft = max(largestDraft, frames.count) }
            }
        }
        let allDrafts = samples.keys.allSatisfy { rendered[$0]?.isDraft == true }
        let comparing = largestDraft == 1 && samples.count > 1 && allDrafts
        let comparison = comparing ? UUID() : nil
        let moving = largestDraft >= 3 && allDrafts
        let values = a["values"]?.bool ?? (comparing || moving)
        let study = values ? try DraftImages.valueStudy(frames) : nil
        if largestDraft > 1 {
            caption += "\n" + ArtDirection.sequenceReview
        } else if largestDraft == 1 {
            caption += "\n" + (comparing ? ArtDirection.comparisonReview : ArtDirection.stillReview)
        }
        let result = try sheetReturn(img, caption: caption, study: study, save: a["save"]?.string, store: s)
        for (id, frames) in samples {
            if let scene = rendered[id] { recordPreview(scene, times: frames.map { $0.0 }, comparison: comparison) }
        }
        return result
    }
}
