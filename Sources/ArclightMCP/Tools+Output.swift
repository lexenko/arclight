import ArclightCore
import CoreGraphics
import Foundation

extension MCPServer {
    func outputTools() -> [Tool] {
        [
            renderFramesTool(),
            exportTool(),
            assetImportTool(),
        ]
    }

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
        var out = ""
        if !warnings.isEmpty {
            out += "\nimage warnings (\(warnings.count)): " + warnings.prefix(4).map(\.line).joined(separator: " | ")
        }
        let other = issues.filter { $0.severity == .warning && !warnings.contains($0) }
        if !other.isEmpty {
            out += "\nvisual warnings (\(other.count)): " + other.prefix(4).map(\.line).joined(separator: " | ")
        }
        if !errs.isEmpty {
            out += "\ncritic errors (\(errs.count)): " + errs.prefix(4).map(\.line).joined(separator: " | ")
        }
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
        func image(_ jpeg: Data) -> JSONValue {
            ["type": "image", "data": .string(jpeg.base64EncodedString()), "mimeType": "image/jpeg"]
        }
        var content = [image(jpg)]
        if let study { content.append(image(study)) }
        let legend = study == nil ? "" : "\nSecond image: small unlabelled grayscale studies in the same order."
        content.append(["type": "text", "text": .string(caption + legend)])
        return content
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
        if times.isEmpty { times = try Self.contactTimes(duration: scene.duration, fps: scene.fps ?? s.project.fps) }
        let remaining = times.dropFirst(Self.singleSheetLimit)
        times = Array(times.prefix(Self.singleSheetLimit))
        let samples = try times.map { t in
            (t, try r.image(scene: scene, project: s.project, assets: s.assetsURL, time: t, scale: sheetScale(a)))
        }
        let img = try ContactSheet.tile(
            samples.map { $0.1 }, labels: times.map { String(format: a["around"] == nil ? "t=%.2fs" : "t=%.4fs", $0) })
        var caption =
            "\(scene.id) rev \(scene.rev) at t=\(times.map { String(format: "%g", $0) }.joined(separator: ", "))"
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
            var times = o["times"]?.doubles ?? []
            if times.isEmpty {
                times = try Self.contactTimes(duration: scene.duration, fps: scene.fps ?? s.project.fps)
            }
            let included = times.prefix(ContactSheet.maxFrames - frames.count)
            omitted += times.count - included.count
            if !included.isEmpty {
                let at = included.map { String(format: "%g", $0) }.joined(separator: ", ")
                header.append("\(id) rev \(scene.rev) at t=\(at)")
            }
            for t in included {
                frames.append(
                    try r.image(scene: scene, project: s.project, assets: s.assetsURL, time: t, scale: scale))
                samples[id, default: []].append((t, frames[frames.count - 1]))
                labels.append("\(id) t=\(String(format: "%.2f", t))s")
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
        let comparing =
            largestDraft == 1 && samples.count > 1 && samples.keys.allSatisfy { rendered[$0]?.isDraft == true }
        let comparison = comparing ? UUID() : nil
        let moving = largestDraft >= 3 && samples.keys.allSatisfy { rendered[$0]?.isDraft == true }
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

    private func renderPixelInspection(
        _ a: [String: JSONValue], store s: ProjectStore, renderer r: Renderer
    ) throws
        -> [JSONValue]
    {
        let id: String
        if let scene = a["scene"]?.string, !scene.isEmpty {
            id = scene
        } else if let first = a["shots"]?.array?.first?.object?["scene"]?.string, !first.isEmpty {
            id = first
        } else {
            throw ToolError("region/focus needs a scene (or shots) to inspect")
        }
        let scene = try s.scene(id)
        let time: Double = a["time"]?.double ?? a["times"]?.doubles?.first ?? (0.15 * scene.duration).rounded(places: 2)
        let (cw, ch) = s.project.size(for: scene)
        let canvas = CGRect(x: 0, y: 0, width: cw, height: ch)

        var rect: CGRect
        var what: String
        var detail = ""
        if let region = a["region"]?.doubles {
            guard region.count == 4 else { throw ToolError("region must be [x, y, w, h]") }
            let (x, y, w, h) = (region[0], region[1], region[2], region[3])
            guard w.isFinite, h.isFinite, w > 0, h > 0 else { throw ToolError("region w and h must be above 0") }
            rect = CGRect(x: x, y: y, width: w, height: h)
            what = "region"
        } else {
            let nodeId = try a.str("focus")
            guard scene.node(nodeId) != nil else { throw ToolError("no node '\(nodeId)' in scene \(id)") }
            guard
                let bounds = ContactSheet.nodeBounds(
                    scene, project: s.project, assets: s.assetsURL, node: nodeId, time: time, expr: r.evaluator.expr)
            else {
                throw ToolError(
                    "node '\(nodeId)' has no measurable visible 2D bounds at t=\(String(format: "%g", time)) — check visibility or inspect region:[x,y,w,h]"
                )
            }
            let pad = max(8, (max(bounds.width, bounds.height) * 0.1).rounded())
            let padded = bounds.insetBy(dx: -pad, dy: -pad).integral
            let limit = CGFloat(ContactSheet.maxInspectionEdge)
            let width = min(padded.width, limit), height = min(padded.height, limit)
            rect = CGRect(
                x: floor(padded.midX - width / 2), y: floor(padded.midY - height / 2), width: width, height: height)
            if bounds.integral.width > limit || bounds.integral.height > limit {
                detail = " (center only, use region:[x,y,w,h] to inspect edges)"
            }
            what = "focus:\(nodeId)"
        }

        rect = rect.intersection(canvas)
        guard !rect.isNull, rect.width >= 1, rect.height >= 1 else {
            throw ToolError("crop is outside the \(cw)x\(ch) canvas")
        }
        // Bound the output while staying 1:1: clamp the crop's long edge, never resample.
        let long = max(rect.width, rect.height)
        if long > CGFloat(ContactSheet.maxInspectionEdge) {
            let k = CGFloat(ContactSheet.maxInspectionEdge) / long
            rect = CGRect(x: rect.minX, y: rect.minY, width: rect.width * k, height: rect.height * k)
        }
        rect = rect.integral

        let full = try r.image(scene: scene, project: s.project, assets: s.assetsURL, time: time, scale: 1)
        guard let crop = ImageData.crop(full, rect) else { throw ToolError("crop failed") }
        if let path = a["save"]?.string { try ImageFile.exportPNG(crop, to: outputURL(path, in: s)) }
        guard let png = ImageData.png(crop) else { throw ToolError("encode failed") }
        var note =
            "\(id) rev \(scene.rev) t=\(String(format: "%g", time)) \(what) "
            + "[\(Int(rect.minX)),\(Int(rect.minY)),\(Int(rect.width)),\(Int(rect.height))] "
            + "\(crop.width)x\(crop.height) native 1:1 PNG" + detail
        if a["region"] != nil, !scene.isDraft, scene.rev <= 3, !reviewedScenes.contains(scene.id) {
            note +=
                "\nHint: finish a complete playable cut and run review_cut (macro check) before polishing detail regions."
        }
        recordPreview(scene, times: [])
        return [
            ["type": "image", "data": .string(png.base64EncodedString()), "mimeType": "image/png"],
            ["type": "text", "text": .string(note)],
        ]
    }

    private func exportTool() -> Tool {
        Tool(
            name: "export",
            description:
                "Export scenes (mp4, hevc, prores w/ alpha, png; audio mixed in; frame=still PNG; join=one combined video) or thumbnail artboards (youtube <2MB jpg, jpg, png). Writes to exports/.",
            schema: schema([
                "scenes": prop("array", nil, extra: ["items": ["type": "string"]]),
                "thumbnail": prop("string"),
                "artboards": prop("array", nil, extra: ["items": ["type": "string"]]),
                "quality": prop("number", "0–1"),
                "format": prop(
                    "string", nil,
                    extra: ["enum": ["mp4", "hevc", "prores", "png", "jpg", "youtube"]]),
                "frame": prop("number", "Still s"),
                "scale": prop("number", "1"),
                "fps": prop("number"),
                "transparent": prop("boolean"),
                "out_dir": prop("string"),
                "join": prop("boolean", "One video"),
            ])
        ) { [unowned self] a in
            let s = try requireStore()
            if let pid = a["thumbnail"]?.string { return try exportThumbnail(pid, a, store: s) }
            let ids = a["scenes"]?.array?.compactMap(\.string) ?? s.orderedScenes.map(\.id)
            guard !ids.isEmpty else { throw ToolError("nothing to export") }
            for id in ids { try SafeName.component(id, what: "scene id") }
            var o = ExportOptions()
            if let f = a["format"]?.string {
                guard let ff = ExportFormat(rawValue: f) else {
                    throw ToolError("format must be mp4, hevc, prores or png (jpg and youtube are for thumbnails)")
                }; o.format = ff
            }
            o.scale = try SafeNumber.positive(a["scale"]?.double ?? 1, "scale", max: SafeNumber.maxScale)
            o.fps = try a["fps"]?.double.map { try SafeNumber.positive($0, "fps", max: SafeNumber.maxFPS) }
            o.transparent = a["transparent"]?.bool
            let dir =
                try a["out_dir"]?.string.map { try outputURL($0, in: s) }
                ?? outputURL(s.url.appendingPathComponent(ProjectLayout.exports).path, in: s)
            let exporter = Exporter(
                renderer: try renderer(), collisionPolicy: chat && a["out_dir"] == nil ? .keepBoth : .fail)
            var lines: [String] = []
            if let t = a["frame"]?.double {
                for id in ids {
                    let scene = try s.scene(id)
                    let u = try exporter.exportStill(
                        scene: scene, project: s.project, assets: s.assetsURL, time: t,
                        to: dir.appendingPathComponent("\(id)@\(String(format: "%g", t))s.png"),
                        scale: o.scale, transparent: o.transparent ?? false)
                    lines.append(u.path)
                }
                return text(lines.joined(separator: "\n"))
            }
            if a["join"]?.bool == true {
                let r = try exporter.export(
                    scenes: try ids.map { try s.scene($0) }, project: s.project, assets: s.assetsURL,
                    to: dir.appendingPathComponent("\(Exporter.joinedName(s.project.name)).\(o.format.ext)"),
                    options: o)
                return text(
                    "\(r.url.path)  \(r.width)x\(r.height)@\(String(format: "%g", r.fps))  \(r.frames) frames  \(ids.count) scenes  \(String(format: "%.1f", r.seconds))s"
                )
            }
            for id in ids {
                let scene = try s.scene(id)
                let r = try exporter.export(
                    scene: scene, project: s.project, assets: s.assetsURL,
                    to: dir.appendingPathComponent("\(id).\(o.format.ext)"), options: o)
                lines.append(
                    "\(r.url.path)  \(r.width)x\(r.height)@\(String(format: "%g", r.fps))  \(r.frames) frames  \(String(format: "%.1f", r.seconds))s"
                )
            }
            return text(lines.joined(separator: "\n"))
        }
    }

    private func assetImportTool() -> Tool {
        Tool(
            name: "asset_import",
            description:
                "Copy an image, audio, or 3D model (.glb/.gltf/.blend via Blender) into assets/. Reports audio loudness or model clips.",
            schema: schema(
                [
                    "path": prop("string"), "name": prop("string"),
                    "replace": prop(
                        "boolean", "Replace an existing file only when explicitly requested. Default keeps both."),
                ],
                required: ["path"])
        ) { [unowned self] a in
            let s = try requireStore()
            let path = try a.str("path")
            if path.contains("://") {
                throw ToolError("Expected a local file. For a public HTTPS landing page use read_page.")
            }
            var src = URL(expandingPath: path)
            let inAssets = s.assetsURL.appendingPathComponent(try a.str("path"))
            if !FileManager.default.fileExists(atPath: src.path), try !a.str("path").contains("/"),
                FileManager.default.fileExists(atPath: inAssets.path)
            {
                src = inAssets
            }
            guard FileManager.default.fileExists(atPath: src.path) else {
                throw ToolError("no file at \(src.path)")
            }
            var name = try a["name"]?.string.map { try SafeName.fileName($0) }
            let generated = chat && AuthorizationPolicy.imageSession(for: src) != nil
            src = try authorization.externalFile(src, in: s, importing: true)
            if a["replace"]?.bool == true {
                let destination = name ?? src.lastPathComponent
                try authorization.authorize(
                    .init(
                        capability: .replace, operation: "Replace asset", detail: destination,
                        project: s.url.lastPathComponent))
            }
            var file = src
            if src.pathExtension.lowercased() == "blend" {
                let base =
                    (name.map { URL(fileURLWithPath: $0).deletingPathExtension().lastPathComponent }
                        ?? src.deletingPathExtension().lastPathComponent)
                let tmp = FileManager.default.temporaryDirectory.appendingPathComponent(
                    "blend-\(UUID().uuidString)")
                try FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: true)
                defer { try? FileManager.default.removeItem(at: tmp) }
                file = try BlendConverter.convert(src, to: tmp.appendingPathComponent("\(base).glb"))
                name = try SafeName.fileName("\(base).glb")
                let n = try s.importAsset(from: file, name: name, replace: a["replace"]?.bool == true)
                let info = (try? Mesh.load(s.assetsURL.appendingPathComponent(n)))?.summary ?? ""
                return text("src: \(n) (exported from \(src.lastPathComponent) with Blender)\n\(info)")
            }
            let n = try s.importAsset(from: file, name: name, replace: a["replace"]?.bool == true)
            ImageAI.recordAsset(n, in: s, imported: true)
            if AudioFiles.readable.contains(src.pathExtension.lowercased()),
                let d = try? AudioDescriptors.measure(s.assetsURL.appendingPathComponent(n))
            {
                return text(
                    "src: \(n) (\(Format.number(d.duration.rounded(places: 2)))s)\nmeasured: \(d.line)\nPlace it with scene_apply {\"op\":\"sound\",\"src\":\"\(n)\",\"offset\":t}; audio_analyze {src, image:true} shows more."
                )
            }
            guard Mesh.extensions.contains(src.pathExtension.lowercased()) else {
                let imported = s.assetsURL.appendingPathComponent(n)
                let report = "src: " + n + rasterSummary(imported)
                guard generated else { return text(report) }
                return generatedArtwork(report, at: imported)
            }
            let mesh = try Mesh.load(s.assetsURL.appendingPathComponent(n))
            return text("src: \(n)\n\(mesh.summary)")
        }
    }

    func exportThumbnail(_ id: String, _ a: [String: JSONValue], store s: ProjectStore) throws -> [JSONValue] {
        let p = try s.thumbnail(id)
        let ids = a["artboards"]?.array?.compactMap(\.string) ?? p.artboards.map(\.id)
        guard !ids.isEmpty else { throw ToolError("the thumbnail has no artboards") }
        let format = a["format"]?.string ?? "youtube"
        var o: StillExporter.Options
        switch format {
        case "youtube": o = .youtube
        case "jpg": o = StillExporter.Options(); o.format = .jpg
        case "png": o = StillExporter.Options(); o.format = .png
        default: throw ToolError("thumbnails export as png, jpg or youtube")
        }
        if let q = a["quality"]?.double {
            guard q > 0, q <= 1 else { throw ToolError("quality must be in 0…1") }
            o.quality = q
        }
        o.transparent = a["transparent"]?.bool ?? false
        let userScale = try a["scale"]?.double.map { try SafeNumber.positive($0, "scale", max: SafeNumber.maxScale) }
        let dir =
            try a["out_dir"]?.string.map { try outputURL($0, in: s) }
            ?? outputURL(s.url.appendingPathComponent(ProjectLayout.exports).path, in: s)
        let ex = StillExporter(renderer: try renderer())
        var lines: [String] = []
        for aid in ids {
            let ab = p.artboards[try p.index(of: aid)]
            o.scale = userScale ?? (format == "youtube" ? StillExporter.youtubeScale(for: ab) : 1)
            let name = try SafeName.component("\(p.id)_\(ab.id).\(o.format.ext)", what: "file name")
            let r = try ex.export(
                artboard: ab, thumbnail: p, project: s.project, assets: s.assetsURL,
                to: dir.appendingPathComponent(name), options: o)
            var line = "\(r.url.path)  \(r.width)x\(r.height)  \(Format.bytes(r.bytes))"
            if let q = r.quality { line += "  q\(String(format: "%.2f", q))" }
            if r.overLimit {
                line += "  WARNING: over YouTube's 2 MB limit — simplify the image or pass a lower quality"
            }
            lines.append(line)
        }
        return text(lines.joined(separator: "\n"))
    }
}
