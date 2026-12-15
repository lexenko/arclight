import ArclightCore
import Foundation

extension MCPServer {
    func outputTools() -> [Tool] {
        [
            renderFramesTool(),
            exportTool(),
            assetImportTool(),
        ]
    }

    private func renderFramesTool() -> Tool {
        Tool(
            name: "render_frames",
            description:
                "Render up to 9 frames of a scene as one labelled JPEG contact sheet (default scale 0.25) plus critic errors.",
            schema: schema(
                [
                    "scene": prop("string"),
                    "times": prop("array", "s", extra: ["items": ["type": "number"]]),
                    "scale": prop("number", "0.25"),
                    "save": prop("string", "PNG path"),
                ], required: ["scene"]), readOnly: true
        ) { [unowned self] a in
            let s = try requireStore()
            let scene = try s.scene(try a.str("scene"))
            var times = a["times"]?.doubles ?? []
            if times.isEmpty { times = [0.15, 0.4, 0.7, 0.98].map { ($0 * scene.duration).rounded(places: 2) } }
            times = Array(times.prefix(9))
            let scale = min(max(a["scale"]?.double ?? 0.25, 0.05), 1)
            let r = try renderer()
            let img = try ContactSheet.render(
                renderer: r, scene: scene, project: s.project, assets: s.assetsURL,
                times: times, scale: scale)
            if let path = a["save"]?.string { try ImageFile.writePNG(img, to: outputURL(path, in: s)) }
            guard let jpg = ContactSheet.jpeg(img) else { throw ToolError("encode failed") }
            var caption =
                "\(scene.id) rev \(scene.rev) at t=\(times.map { String(format: "%g", $0) }.joined(separator: ", "))"
            let errs = SceneCritic.analyze(scene, project: s.project, expr: r.evaluator.expr).filter {
                $0.severity == .error
            }
            if !errs.isEmpty {
                caption += "\ncritic errors (\(errs.count)): " + errs.prefix(4).map(\.line).joined(separator: " | ")
            }
            return [
                ["type": "image", "data": .string(jpg.base64EncodedString()), "mimeType": "image/jpeg"],
                ["type": "text", "text": .string(caption)],
            ]
        }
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
            let exporter = Exporter(renderer: try renderer())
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
            var src = URL(expandingPath: try a.str("path"))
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
            src = try authorization.externalFile(src, in: s)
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
            if AudioFiles.readable.contains(src.pathExtension.lowercased()),
                let d = try? AudioDescriptors.measure(s.assetsURL.appendingPathComponent(n))
            {
                return text(
                    "src: \(n) (\(Format.number(d.duration.rounded(places: 2)))s)\nmeasured: \(d.line)\nPlace it with scene_apply {\"op\":\"sound\",\"src\":\"\(n)\",\"offset\":t}; audio_analyze {src, image:true} shows more."
                )
            }
            guard Mesh.extensions.contains(src.pathExtension.lowercased()) else { return text("src: " + n) }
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
