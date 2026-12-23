import CoreGraphics
import Foundation
import ImageIO
import simd

extension SceneCritic {
    static func checkImageQuality(
        nodes: [EvalNode], time T: Double, assets: URL?, state: inout LayoutState
    ) -> [SceneIssue] {
        var out: [SceneIssue] = []
        guard let assets else { return [] }
        for n in nodes where n.node.type == "image" {
            let id = n.node.id
            if state.upscaleWarned.contains(id), state.distortionWarned.contains(id) { continue }
            guard let geometry = imageGeometry(n, assets: assets, cache: &state.imageSizes) else { continue }
            let vw = Double(geometry.visible.width), vh = Double(geometry.visible.height)
            let sampledW = Double(geometry.sampled.width), sampledH = Double(geometry.sampled.height)
            let ex = n.world * SIMD4<Float>(Float(vw), 0, 0, 0)
            let ey = n.world * SIMD4<Float>(0, Float(vh), 0, 0)
            let sw = Double(simd_length(SIMD2(ex.x, ex.y)))
            let sh = Double(simd_length(SIMD2(ey.x, ey.y)))
            guard sampledW > 0, sampledH > 0, sw > 0, sh > 0,
                [sw, sh, sampledW, sampledH].allSatisfy({ $0.isFinite && $0 < Double(Int32.max) })
            else { continue }
            if !state.upscaleWarned.contains(id) {
                let scale = max(sw / sampledW, sh / sampledH)
                if scale > 1.5 {
                    state.upscaleWarned.insert(id)
                    out.append(
                        SceneIssue(
                            severity: .warning, category: .layout, node: id, time: T,
                            message:
                                "upscaled \(String(format: "%.2f", scale))x (\(Int(sw.rounded()))x\(Int(sh.rounded()))px on screen from \(Int(sampledW.rounded()))x\(Int(sampledH.rounded()))px of source) — use a higher-resolution image or reduce width/height/scale"
                        ))
                }
            }
            if !state.distortionWarned.contains(id) {
                let screenAspect = sw / sh, sourceAspect = sampledW / sampledH
                let distortion = max(screenAspect / sourceAspect, sourceAspect / screenAspect)
                if distortion > 1.15 {
                    state.distortionWarned.insert(id)
                    out.append(
                        SceneIssue(
                            severity: .warning, category: .layout, node: id, time: T,
                            message:
                                "aspect distorted \(String(format: "%.2f", distortion))x — use fit \"cover\" or \"contain\", match width/height to the source aspect, or keep scale uniform"
                        ))
                }
            }
        }
        return out
    }

    /// Local drawn size and sampled source pixels after crop and fit, without loading a GPU texture.
    static func imageGeometry(
        _ n: EvalNode, assets: URL, cache: inout [String: CGSize?]
    ) -> (visible: CGSize, sampled: CGSize)? {
        let src = n.str("src", "")
        guard !src.isEmpty, !src.hasPrefix("/") else { return nil }
        let url = AssetPath.url(src, assets: assets)
        let cached: CGSize?
        if let hit = cache[url.path] {
            cached = hit
        } else {
            let ext = url.pathExtension.lowercased()
            guard PathGuard.isInside(url, root: assets),
                PathGuard.isInside(assets, root: assets.deletingLastPathComponent()),
                ["png", "jpg", "jpeg", "webp", "heic", "tiff", "tif", "gif", "bmp"].contains(ext)
            else { return nil }
            cached = imagePixelSize(url)
            cache[url.path] = cached
        }
        guard let px = cached else { return nil }
        let tw = Double(px.width), th = Double(px.height)
        let box = Renderer.imageSize(n, pixels: px)
        guard box.width > 0, box.height > 0 else { return nil }
        let q = Renderer.imageQuad(n, box: box, texture: (Int(tw), Int(th)))
        // rect is the full-texture quad, clip the visible box: sampled source = texture * visible / full.
        let cropped = q.clip != TexU.noClip
        let vw = Double(cropped ? q.clip.z - q.clip.x : q.rect.z)
        let vh = Double(cropped ? q.clip.w - q.clip.y : q.rect.w)
        let fw = Double(q.rect.z), fh = Double(q.rect.w)
        guard vw > 0, vh > 0, fw > 0, fh > 0 else { return nil }
        return (CGSize(width: vw, height: vh), CGSize(width: tw * vw / fw, height: th * vh / fh))
    }

    private static func imagePixelSize(_ url: URL) -> CGSize? {
        guard let src = CGImageSourceCreateWithURL(url as CFURL, nil),
            CGImageSourceGetCount(src) > 0,
            let props = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [String: Any],
            let w = props[kCGImagePropertyPixelWidth as String] as? Int,
            let h = props[kCGImagePropertyPixelHeight as String] as? Int,
            w > 0, h > 0
        else { return nil }
        return CGSize(width: w, height: h)
    }

    static func checkDuplicateHeroImages(
        nodes: [EvalNode], rects: [String: CGRect], width W: Double, height H: Double, time T: Double,
        state: inout LayoutState
    ) -> [SceneIssue] {
        let canvas = CGRect(x: 0, y: 0, width: W, height: H)
        guard W > 0, H > 0 else { return [] }
        var bySource: [String: [(id: String, rect: CGRect)]] = [:]
        for n in nodes where n.node.type == "image" {
            let src = n.str("src", "").trimmingCharacters(in: .whitespacesAndNewlines)
            guard !src.isEmpty else { continue }
            let key = src.hasPrefix("./") ? String(src.dropFirst(2)) : src
            guard !state.duplicateHeroWarned.contains(key), let r = rects[n.node.id], r.width > 0, r.height > 0
            else { continue }
            guard !(r.width >= 0.9 * W && r.height >= 0.9 * H) else { continue }
            let inter = r.intersection(canvas)
            guard !inter.isNull, inter.width > 0, inter.height > 0 else { continue }
            let visible = (inter.width * inter.height) / (r.width * r.height)
            guard visible >= 0.5, r.width >= 0.2 * W, r.height >= 0.2 * H else { continue }
            // A highlight or shadow pass can reuse the same pixels at the same position.
            // Keep detecting repeated subjects at distinct locations even in a blend mode.
            if n.str("blend", "normal") != "normal",
                bySource[key]?.contains(where: { $0.rect == r }) == true
            {
                continue
            }
            bySource[key, default: []].append((n.node.id, r))
        }
        var out: [SceneIssue] = []
        for key in bySource.keys.sorted() {
            guard let hits = bySource[key], hits.count >= 3 else { continue }
            state.duplicateHeroWarned.insert(key)
            let ids = hits.map { $0.id }.sorted().joined(separator: ", ")
            out.append(
                SceneIssue(
                    severity: .warning, category: .layout, node: nil, time: T,
                    message:
                        "duplicate hero images: \(hits.count) simultaneous oversized copies of \"\(key)\" (\(ids)) — keep one hero instance or vary timing, crop or source"
                ))
        }
        return out
    }
}
