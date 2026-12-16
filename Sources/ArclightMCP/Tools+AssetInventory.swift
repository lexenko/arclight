import ArclightCore
import Foundation
import ImageIO

extension MCPServer {
    func assetListTool() -> Tool {
        Tool(
            name: "asset_list",
            description:
                "Project files, raster dimensions, recorded origin and scene usage. Pass one name for visible bounds [x,y,w,h] in source pixels from top left.",
            schema: schema(["name": prop("string"), "offset": prop("integer", "Next page start")]),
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
            let start = try SafeNumber.int(args["offset"]?.double ?? 0, "offset", in: 0...Int(Int32.max))
            let keys: Set<URLResourceKey> = [.isRegularFileKey, .isSymbolicLinkKey]
            let files = try FileManager.default.contentsOfDirectory(
                at: directory, includingPropertiesForKeys: Array(keys), options: [.skipsHiddenFiles]
            ).filter { url in
                guard requested == nil || requested == url.lastPathComponent,
                    let info = try? url.resourceValues(forKeys: keys)
                else { return false }
                return info.isRegularFile == true && info.isSymbolicLink == false
            }.sorted { $0.lastPathComponent < $1.lastPathComponent }
            if requested != nil && files.isEmpty { throw ToolError("No such project asset") }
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
                var line = compactJSON(name) + rasterSummary(url, inspect: requested != nil)
                if let origin = origins[name] { line += " origin=" + compactJSON(origin) }
                if let scenes = usage[name] { line += " scenes=" + scenes.sorted().joined(separator: ",") }
                lines.append(line)
            }
            if start + 40 < files.count { lines.append("next offset=\(start + 40)") }
            return text(lines.joined(separator: "\n"))
        }
    }
}

func rasterSummary(_ url: URL, inspect: Bool = true) -> String {
    guard ["png", "jpg", "jpeg", "webp", "heic", "tif", "tiff", "gif"].contains(url.pathExtension.lowercased()),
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
