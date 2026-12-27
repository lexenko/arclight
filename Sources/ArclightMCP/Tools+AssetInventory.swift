import ArclightCore
import Foundation
import ImageIO

extension MCPServer {
    // The write already succeeded. A preview failure must never trigger a second paid generation.
    func generatedArtwork(_ report: String, at url: URL) -> [JSONValue] {
        guard chat else { return text(report) }
        guard let info = try? url.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey]),
            info.isRegularFile == true, info.isSymbolicLink == false,
            let image = try? assetPreview([url], labels: [])
        else {
            return text(
                report
                    + "\nSaved without preview. Inspect with asset_list before use. Do not regenerate just to preview.")
        }
        return text(report + "\n" + ArtDirection.sourceCheck) + [image]
    }

    func assetListTool() -> Tool {
        Tool(
            name: "asset_list",
            description:
                "Project files, dimensions, origin and scene usage. Pass name for visible bounds [x,y,w,h] from top left, or preview for an ordered image sheet without creating a scene.",
            schema: schema([
                "name": prop("string", "Exact filename or a file extension such as .glb or .wav."),
                "offset": prop("integer", "Next page start"),
                "preview": prop(
                    "array", "Project image filenames in viewing order. Omit name and offset.",
                    extra: [
                        "items": prop("string"), "minItems": 1, "maxItems": .number(Double(ContactSheet.maxFrames)),
                    ]),
            ]),
            readOnly: true
        ) { [unowned self] args in
            let store = try requireStore()
            let directory = store.assetsURL
            guard
                directory.resolvingSymlinksInPath().standardizedFileURL.path
                    == store.url.resolvingSymlinksInPath().appendingPathComponent(ProjectLayout.assets)
                    .standardizedFileURL.path
            else { throw ToolError("Expected a local assets directory") }
            let requested = args["name"]?.string
            let suffix = requested.flatMap { name -> String? in
                guard name.first == ".", name.count > 1, name.dropFirst().allSatisfy({ $0.isLetter || $0.isNumber })
                else { return nil }
                return String(name.dropFirst()).lowercased()
            }
            let start = try SafeNumber.int(args["offset"]?.double ?? 0, "offset", in: 0...Int(Int32.max))
            let keys: Set<URLResourceKey> = [.isRegularFileKey, .isSymbolicLinkKey]
            let entries: [URL]
            do {
                entries = try FileManager.default.contentsOfDirectory(
                    at: directory, includingPropertiesForKeys: Array(keys), options: [.skipsHiddenFiles])
            } catch CocoaError.fileReadNoSuchFile {
                // A new project has no assets directory until its first import.
                entries = []
            }
            let files = entries.filter { url in
                guard
                    requested == nil || requested == url.lastPathComponent || suffix == url.pathExtension.lowercased(),
                    let info = try? url.resourceValues(forKeys: keys)
                else { return false }
                return info.isRegularFile == true && info.isSymbolicLink == false
            }.sorted { $0.lastPathComponent < $1.lastPathComponent }
            if let preview = args["preview"] {
                guard args["name"] == nil, args["offset"] == nil, let names = preview.array,
                    (1...ContactSheet.maxFrames).contains(names.count)
                else { throw ToolError("Use preview alone with 1–\(ContactSheet.maxFrames) project image names.") }
                // Only open URLs from the filtered inventory, never a caller-supplied path.
                return try assetSheet(
                    names.map { value in
                        guard let name = value.string, let url = files.first(where: { $0.lastPathComponent == name })
                        else { throw ToolError("No such project image: \(compactJSON(value))") }
                        return url
                    })
            }
            if requested != nil && suffix == nil && files.isEmpty { throw ToolError("No such project asset") }
            var usage = [String: Set<String>]()
            for scene in store.scenes.values {
                var names = scene.nodes.compactMap { $0.props["src"]?.json.string }
                if let audio = scene.audio { names.append(audio.src) }
                names += (scene.sounds ?? []).map(\.src)
                for name in names { usage[name, default: []].insert(scene.id) }
            }
            let origins = ImageAI.assetOrigins(store)
            var lines = ["\(files.count) asset(s)"]
            for url in files.dropFirst(start).prefix(40) {
                let name = url.lastPathComponent
                var line = compactJSON(name) + rasterSummary(url, inspect: requested != nil && suffix == nil)
                if let origin = origins[name] { line += " origin=" + compactJSON(origin) }
                if let scenes = usage[name] { line += " scenes=" + scenes.sorted().joined(separator: ",") }
                lines.append(line)
            }
            if start + 40 < files.count { lines.append("next offset=\(start + 40)") }
            return text(lines.joined(separator: "\n"))
        }
    }
}

private let rasterExtensions: Set<String> = ["png", "jpg", "jpeg", "webp", "heic", "tif", "tiff", "gif"]

private func assetSheet(_ urls: [URL]) throws -> [JSONValue] {
    let labels = urls.indices.map { String($0 + 1) }
    let legend = urls.indices.map { "\(labels[$0])  \(compactJSON(urls[$0].lastPathComponent))" }
    return text(legend.joined(separator: "\n")) + [try assetPreview(urls, labels: labels)]
}

private func assetPreview(_ urls: [URL], labels: [String]) throws -> JSONValue {
    let edge = urls.count == 1 ? 768 : urls.count <= 4 ? 512 : urls.count <= 9 ? 400 : 300
    let options: [CFString: Any] = [
        kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true,
        kCGImageSourceThumbnailMaxPixelSize: edge,
    ]
    let thumbnails = try urls.map { url in
        guard rasterExtensions.contains(url.pathExtension.lowercased()),
            let source = CGImageSourceCreateWithURL(url as CFURL, nil),
            let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
        else { throw ToolError("Cannot preview project image \(compactJSON(url.lastPathComponent))") }
        return image
    }
    let sheet = try ContactSheet.tile(thumbnails, labels: labels)
    guard let jpeg = ContactSheet.jpeg(sheet, quality: 0.88) else { throw ToolError("Cannot encode asset preview") }
    return MediaBlock.jpeg(jpeg)
}

func rasterSummary(_ url: URL, inspect: Bool = true) -> String {
    guard rasterExtensions.contains(url.pathExtension.lowercased()),
        let source = CGImageSourceCreateWithURL(url as CFURL, nil),
        let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
        let w = props[kCGImagePropertyPixelWidth] as? Int, let h = props[kCGImagePropertyPixelHeight] as? Int,
        w > 0, h > 0
    else { return "" }
    let size = " \(w)x\(h)"
    guard inspect else { return size }
    guard w <= 16_777_216 / h, let image = CGImageSourceCreateImageAtIndex(source, 0, nil),
        let ctx = ImageData.context(w, h),
        let data = ctx.data?.assumingMemoryBound(to: UInt8.self)
    else { return size + " bounds=unavailable" }
    ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
    var left = w, right = -1, top = h, bottom = -1, transparent = false
    let stride = ctx.bytesPerRow
    for y in 0..<h {
        for x in 0..<w {
            let a = data[y * stride + x * 4 + 3]
            if a < 255 { transparent = true }
            if a == 0 { continue }
            left = min(left, x); right = max(right, x)
            top = min(top, y); bottom = max(bottom, y)
        }
    }
    guard right >= 0 else { return size + " fully transparent, bounds=empty" }
    return size + (transparent ? " transparency" : " opaque")
        + " bounds=[\(left),\(top),\(right-left+1),\(bottom-top+1)]"
}
