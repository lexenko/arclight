import CoreGraphics
import Foundation
import MetalKit
import simd

/// Owned by a renderer on its encoding thread. The command buffer retains any
/// texture already in flight. Never keep a whole image sequence on the GPU.
final class PictureCache {
    private struct Entry { let texture: MTLTexture; var access: UInt64 }
    private let budget: Int
    private var entries: [String: Entry] = [:]
    private var clock: UInt64 = 0
    private(set) var bytes = 0
    var isEmpty: Bool { entries.isEmpty }
    init(budget: Int = 192 * 1024 * 1024) { self.budget = budget }
    func contains(_ key: String) -> Bool { entries[key] != nil }
    func read(_ key: String) -> MTLTexture? {
        guard let entry = entries[key] else { return nil }
        clock &+= 1
        entries[key]?.access = clock
        return entry.texture
    }
    func insert(_ texture: MTLTexture, key: String, source: String) {
        for old in entries.keys.filter({ $0.hasPrefix(source) }) { remove(old) }
        // Keep at least one texture even for a very large still.
        while bytes + texture.allocatedSize > budget || entries.count >= 1024 {
            guard let oldest = entries.min(by: { $0.value.access < $1.value.access })?.key else { break }
            remove(oldest)
        }
        clock &+= 1
        entries[key] = Entry(texture: texture, access: clock)
        bytes += texture.allocatedSize
    }
    private func remove(_ key: String) { bytes -= entries.removeValue(forKey: key)?.texture.allocatedSize ?? 0 }
}

extension TexU {
    static let noClip = SIMD4<Float>(-1e7, -1e7, 1e7, 1e7)
}

/// The loader may finish on any queue. Only the renderer touches the live image cache.
final class UpcomingImages: @unchecked Sendable {
    private let lock = NSLock()
    private var pending: Set<String> = []
    private var ready: [String: MTLTexture] = [:]

    func request(_ key: String, url: URL, loader: MTKTextureLoader) {
        let accepted = lock.withLock {
            pending.count < 4 && ready[key] == nil && pending.insert(key).inserted
        }
        guard accepted else { return }
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            guard let self else { return }
            let texture = Renderer.loadImageTexture(url, loader: loader, linear: false)
            self.lock.withLock {
                self.pending.remove(key)
                if self.ready.count < 4 { self.ready[key] = texture }
            }
        }
    }

    func take(_ key: String) -> MTLTexture? { lock.withLock { ready.removeValue(forKey: key) } }
    func retain(_ keys: Set<String>) { lock.withLock { ready = ready.filter { keys.contains($0.key) } } }
}

extension Renderer {
    static func imageOptions(linear: Bool) -> [MTKTextureLoader.Option: Any] {
        [
            .SRGB: !linear, .generateMipmaps: true, .allocateMipmaps: true,
            .textureUsage: MTLTextureUsage.shaderRead.rawValue,
            .textureStorageMode: MTLStorageMode.private.rawValue,
        ]
    }

    static func loadImageTexture(_ url: URL, loader: MTKTextureLoader, linear: Bool) -> MTLTexture? {
        let options = imageOptions(linear: linear)
        if let texture = try? loader.newTexture(URL: url, options: options) { return texture }
        // Some indexed PNGs decode in ImageIO but fail in MetalKit, even via its CGImage overload.
        // Expand the palette once at native resolution and keep the same sampler and colour settings.
        guard url.pathExtension.lowercased() == "png", let source = try? ImageData.load(url),
            source.colorSpace?.model == .indexed, source.width <= SafeNumber.maxCanvas,
            source.height <= SafeNumber.maxCanvas,
            source.width * source.height <= 32 * 1024 * 1024,
            let expanded = ImageData.resize(source, source.width, source.height)
        else { return nil }
        return try? loader.newTexture(cgImage: expanded, options: options)
    }

    // Playback prefetch and synchronous loads must address the same colour space and revision.
    static func imageCacheKey(_ path: String, linear: Bool) -> (key: String, source: String) {
        let source = path + (linear ? "#linear#" : "#srgb#")
        return (source + FileStamp.version(path), source)
    }

    /// Speculate only during playback. A seek, changed file or late load still takes the normal draw path.
    public func prepareUpcomingImages(scene: Scene, assets: URL?, time: Double) {
        if let lastLookahead, time >= lastLookahead, time - lastLookahead < 0.2 { return }
        lastLookahead = time
        var keys = Set<String>()
        for node in scene.nodes where node.type == "image" {
            guard let start = node.start, start >= time - 0.25, start <= time + 1,
                case .value(.string(let src)) = node.props["src"], !src.isEmpty
            else { continue }
            let url = AssetPath.url(src, assets: assets)
            if MovieAsset.supports(url) { continue }
            let key = Self.imageCacheKey(url.path, linear: false).key
            guard !images.contains(key), !missingImages.contains(key), keys.insert(key).inserted else { continue }
            upcomingImages.request(key, url: url, loader: textureLoader)
            if keys.count == 4 { break }
        }
        upcomingImages.retain(keys)
    }

    func texture(src: String, assets: URL?, linear: Bool = false) -> MTLTexture? {
        let url = AssetPath.url(src, assets: assets)
        let (key, prefix) = Self.imageCacheKey(url.path, linear: linear)
        if let t = images.read(key) { return t }
        if missingImages.contains(key) { return nil }
        let t =
            upcomingImages.take(key)
            ?? Self.loadImageTexture(url, loader: textureLoader, linear: linear)
        if let t {
            images.insert(t, key: key, source: prefix)
        } else {
            if missingImages.count > 512 { missingImages.removeAll() }
            missingImages.insert(key)
        }
        return t
    }

    func drawImage(_ n: EvalNode, mvp: simd_float4x4, assets: URL?, enc: MTLRenderCommandEncoder) {
        guard let tex = pictureTexture(n, assets: assets) else { return }
        let q = Renderer.imageQuad(n, box: imageSize(n, texture: tex), texture: (tex.width, tex.height))
        var u = TexU(
            mvp: mvp, unit: matrix_identity_float4x4, rect: q.rect,
            color: SIMD4(1, 1, 1, Float(n.opacity)), clip: q.clip, mode: SIMD4(1, 0, 0, 0))
        if worldStage != .off, let src = n.props["depth"]?.string, !src.isEmpty,
            let depth = texture(src: src, assets: assets, linear: true)
        {
            let seg = Float(min(max(n.num("segments", 160), 8), 512))
            let aspect = q.rect.z / max(q.rect.w, 1e-3)
            let cols = aspect >= 1 ? seg : max(8, (seg * aspect).rounded())
            let rows = aspect >= 1 ? max(8, (seg / aspect).rounded()) : seg
            u.mode = SIMD4(1, cols, rows, Float(n.num("depthAmount", 200)))
            enc.setRenderPipelineState(reliefPipeline)
            enc.setVertexBytes(&u, length: MemoryLayout<TexU>.stride, index: 0)
            enc.setFragmentBytes(&u, length: MemoryLayout<TexU>.stride, index: 0)
            enc.setVertexTexture(depth, index: 0)
            enc.setVertexSamplerState(sampler, index: 0)
            enc.setFragmentTexture(tex, index: 0)
            enc.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: Int(cols * rows) * 6)
            return
        }
        enc.setRenderPipelineState(texPipeline)
        drawTexturedQuad(&u, texture: tex, enc: enc)
    }

    static func imageQuad(_ n: EvalNode, box: CGSize, texture: (Int, Int)) -> (rect: SIMD4<Float>, clip: SIMD4<Float>) {
        var c = [0.0, 0.0, 1.0, 1.0]
        if let a = n.props["crop"]?.doubles, a.count == 4 {
            let x = min(max(a[0], 0), 1), y = min(max(a[1], 0), 1)
            c = [x, y, min(max(a[2], 0.001), 1 - x), min(max(a[3], 0.001), 1 - y)]
        }
        var w = Double(box.width), h = Double(box.height)
        let boxed = n.props["width"] != nil && n.props["height"] != nil
        let fit = boxed ? n.str("fit", "stretch") : "stretch"
        let visible = Double(texture.0) * c[2] / max(Double(texture.1) * c[3], 1e-6)
        let boxAspect = w / max(h, 1e-6)
        if fit == "cover" {
            if visible > boxAspect {
                let nw = c[2] * boxAspect / visible; c[0] += (c[2] - nw) / 2; c[2] = nw
            } else {
                let nh = c[3] * visible / boxAspect; c[1] += (c[3] - nh) / 2; c[3] = nh
            }
        } else if fit == "contain" {
            if visible > boxAspect { h = w / visible } else { w = h * visible }
        } else if !boxed, n.props["crop"] != nil {
            h = w / visible
        }
        let fw = w / c[2], fh = h / c[3]
        let rect = SIMD4<Float>(Float(-w / 2 - c[0] * fw), Float(-h / 2 - c[1] * fh), Float(fw), Float(fh))
        let cropped = c != [0, 0, 1, 1]
        let clip = cropped ? SIMD4<Float>(Float(-w / 2), Float(-h / 2), Float(w / 2), Float(h / 2)) : TexU.noClip
        return (rect, clip)
    }

    func imageSize(_ n: EvalNode, texture tex: MTLTexture) -> CGSize {
        Self.imageSize(n, pixels: CGSize(width: tex.width, height: tex.height))
    }

    static func imageSize(_ n: EvalNode, pixels: CGSize) -> CGSize {
        let aspect = Double(pixels.width) / Double(max(pixels.height, 1))
        var w = n.props["width"]?.double, h = n.props["height"]?.double
        if w == nil && h == nil {
            w = Double(pixels.width); h = Double(pixels.height)
        } else if w == nil {
            w = h! * aspect
        } else if h == nil {
            h = w! / aspect
        }
        return CGSize(width: w!, height: h!)
    }

    func drawTexturedQuad(_ u: inout TexU, texture: MTLTexture, enc: MTLRenderCommandEncoder) {
        enc.setVertexBytes(&u, length: MemoryLayout<TexU>.stride, index: 0)
        enc.setFragmentBytes(&u, length: MemoryLayout<TexU>.stride, index: 0)
        enc.setFragmentTexture(texture, index: 0)
        enc.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4)
    }
}
