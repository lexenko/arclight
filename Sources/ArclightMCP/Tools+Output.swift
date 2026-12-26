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
            let o = try exportOptions(a)
            let dir = try exportDirectory(a, store: s)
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
                return text(exportSummary(r, scenes: ids.count))
            }
            for id in ids {
                let scene = try s.scene(id)
                let r = try exporter.export(
                    scene: scene, project: s.project, assets: s.assetsURL,
                    to: dir.appendingPathComponent("\(id).\(o.format.ext)"), options: o)
                lines.append(exportSummary(r))
            }
            return text(lines.joined(separator: "\n"))
        }
    }

    private func exportOptions(_ a: [String: JSONValue]) throws -> ExportOptions {
        var o = ExportOptions()
        if let f = a["format"]?.string {
            guard let ff = ExportFormat(rawValue: f) else {
                throw ToolError("format must be mp4, hevc, prores or png (jpg and youtube are for thumbnails)")
            }
            o.format = ff
        }
        o.scale = try SafeNumber.positive(a["scale"]?.double ?? 1, "scale", max: SafeNumber.maxScale)
        o.fps = try a["fps"]?.double.map { try SafeNumber.positive($0, "fps", max: SafeNumber.maxFPS) }
        o.transparent = a["transparent"]?.bool
        return o
    }

    private func exportDirectory(_ a: [String: JSONValue], store s: ProjectStore) throws -> URL {
        try a["out_dir"]?.string.map { try outputURL($0, in: s) }
            ?? outputURL(s.url.appendingPathComponent(ProjectLayout.exports).path, in: s)
    }

    private func exportSummary(_ r: ExportResult, scenes: Int? = nil) -> String {
        let count = scenes.map { "\($0) scenes  " } ?? ""
        return "\(r.url.path)  \(r.width)x\(r.height)@\(String(format: "%g", r.fps))  \(r.frames) frames  "
            + count + "\(String(format: "%.1f", r.seconds))s"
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
        let dir = try exportDirectory(a, store: s)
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
