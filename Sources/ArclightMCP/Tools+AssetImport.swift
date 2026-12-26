import ArclightCore
import Foundation

extension MCPServer {
    func assetImportTool() -> Tool {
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
            let store = try requireStore()
            let url = try localAsset(a.str("path"), store: store)
            let name = try a["name"]?.string.map { try SafeName.fileName($0) }
            let generated = chat && AuthorizationPolicy.imageSession(for: url) != nil
            let src = try authorization.externalFile(url, in: store, importing: true)
            let replace = a["replace"]?.bool == true
            if replace {
                try authorization.authorize(
                    .init(
                        capability: .replace, operation: "Replace asset", detail: name ?? src.lastPathComponent,
                        project: store.url.lastPathComponent))
            }
            if src.pathExtension.lowercased() == "blend" {
                return try importBlend(src, name: name, replace: replace, store: store)
            }
            let installed = try store.importAsset(from: src, name: name, replace: replace)
            ImageAI.recordAsset(installed, in: store, imported: true)
            return try describeImport(installed, source: src, generated: generated, store: store)
        }
    }

    private func localAsset(_ path: String, store s: ProjectStore) throws -> URL {
        if path.contains("://") {
            throw ToolError("Expected a local file. For a public HTTPS landing page use read_page.")
        }
        var src = URL(expandingPath: path)
        let inAssets = s.assetsURL.appendingPathComponent(path)
        if !FileManager.default.fileExists(atPath: src.path), !path.contains("/"),
            FileManager.default.fileExists(atPath: inAssets.path)
        {
            src = inAssets
        }
        guard FileManager.default.fileExists(atPath: src.path) else {
            throw ToolError("no file at \(src.path)")
        }
        return src
    }

    private func importBlend(_ src: URL, name: String?, replace: Bool, store s: ProjectStore) throws -> [JSONValue] {
        let base =
            (name.map { URL(fileURLWithPath: $0).deletingPathExtension().lastPathComponent }
                ?? src.deletingPathExtension().lastPathComponent)
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent(
            "blend-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmp) }
        let file = try BlendConverter.convert(src, to: tmp.appendingPathComponent("\(base).glb"))
        let safeName = try SafeName.fileName("\(base).glb")
        let n = try s.importAsset(from: file, name: safeName, replace: replace)
        let info = (try? Mesh.load(s.assetsURL.appendingPathComponent(n)))?.summary ?? ""
        return text("src: \(n) (exported from \(src.lastPathComponent) with Blender)\n\(info)")
    }

    private func describeImport(
        _ n: String, source src: URL, generated: Bool, store s: ProjectStore
    ) throws -> [JSONValue] {
        let imported = s.assetsURL.appendingPathComponent(n)
        if AudioFiles.readable.contains(src.pathExtension.lowercased()),
            let d = try? AudioDescriptors.measure(imported)
        {
            return text(
                "src: \(n) (\(Format.number(d.duration.rounded(places: 2)))s)\nmeasured: \(d.line)\nPlace it with scene_apply {\"op\":\"sound\",\"src\":\"\(n)\",\"offset\":t}; audio_analyze {src, image:true} shows more."
            )
        }
        guard Mesh.extensions.contains(src.pathExtension.lowercased()) else {
            let report = "src: " + n + rasterSummary(imported)
            guard generated else { return text(report) }
            return generatedArtwork(report, at: imported)
        }
        let mesh = try Mesh.load(imported)
        return text("src: \(n)\n\(mesh.summary)")
    }
}
