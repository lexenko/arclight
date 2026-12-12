import CoreGraphics
import Foundation
import Metal
import simd

final class SymbolRasterCache {
    struct Entry {
        let texture: MTLTexture
        let rect: SIMD4<Float>
    }

    let device: MTLDevice
    private var sprites: [String: VectorSprite?] = [:]
    private var rasters: [String: Entry?] = [:]
    static let maxPixels: CGFloat = 4096

    init(device: MTLDevice) { self.device = device }

    func sprite(_ id: String, project: URL?) -> VectorSprite? {
        sprite(id, project: project, stamp: Self.stamp(project: project))
    }

    private func sprite(_ id: String, project: URL?, stamp: String) -> VectorSprite? {
        let key = "\(stamp)|\(id)"
        if let s = sprites[key] { return s }
        if sprites.count > 256 { sprites.removeAll() }
        let s = Symbols.sprite(id, project: project)
        sprites[key] = .some(s)
        return s
    }

    static func stamp(project: URL?) -> String {
        var s = fileDate(Symbols.userLibrary)
        if let project { s = "\(project.path)|\(s)|\(fileDate(project.appendingPathComponent("symbols")))" }
        return s
    }

    static func fileDate(_ url: URL) -> String {
        let s = FileStamp.of(url.path)
        return s == 0 ? "-" : "\(s)"
    }

    static func extent(_ s: VectorSprite, size: Double) -> CGSize {
        let b = s.bounds
        return CGSize(width: b.width * size, height: b.height * size)
    }

    func get(_ id: String, project: URL?, size: Double, pixelScale: Float) -> Entry? {
        let stamp = Self.stamp(project: project)
        guard size > 0, let s = sprite(id, project: project, stamp: stamp) else { return nil }
        let b = s.bounds
        guard !b.isNull, b.width > 0, b.height > 0 else { return nil }
        let ext = Self.extent(s, size: size)
        var q = CGFloat(pow(1.05, (log(max(Double(pixelScale), 0.02)) / log(1.05)).rounded()))
        q = min(q, Self.maxPixels / max(ext.width, ext.height))
        let rasterH = max(1, (ext.height * q).rounded())
        let key = "\(stamp)|\(id)|\(size)|\(Int(rasterH))"
        if let e = rasters[key] { return e }
        if rasters.count > 256 { rasters.removeAll() }
        let k = rasterH / b.height
        q = rasterH / ext.height
        let pad: CGFloat = 2
        let w = Int(ceil(b.width * k + pad * 2)), h = Int(ceil(b.height * k + pad * 2))
        guard let ctx = CoverageMask.context(width: w, height: h) else { rasters[key] = .some(nil); return nil }
        ctx.translateBy(x: pad, y: pad)
        ctx.scaleBy(x: k, y: k)
        ctx.translateBy(x: -b.minX, y: -b.minY)
        for f in s.fills { ctx.addPath(f) }
        ctx.fillPath(using: s.evenOdd ? .evenOdd : .winding)

        guard let tex = CoverageMask.texture(ctx, device: device) else { rasters[key] = .some(nil); return nil }
        let topPad = CGFloat(h) - pad - b.height * k
        let rect = SIMD4<Float>(
            Float(-ext.width / 2 - pad / q), Float(-ext.height / 2 - topPad / q),
            Float(CGFloat(w) / q), Float(CGFloat(h) / q))
        let e = Entry(texture: tex, rect: rect)
        rasters[key] = e
        return e
    }
}

extension Renderer {
    func drawSymbol(_ n: EvalNode, mvp: simd_float4x4, pxScale: Float, assets: URL?, enc: MTLRenderCommandEncoder) {
        guard
            let e = symbolRasters.get(
                n.str("symbol", Schema.defaultSymbol), project: assets?.deletingLastPathComponent(),
                size: n.num("size", 200), pixelScale: pxScale)
        else { return }
        let fill = n.color("fill") ?? foreground
        var u = TexU(
            mvp: mvp, unit: matrix_identity_float4x4, rect: e.rect, color: fill.linearPremultiplied(opacity: n.opacity),
            clip: TexU.noClip, mode: .zero)
        enc.setRenderPipelineState(texPipeline)
        drawTexturedQuad(&u, texture: e.texture, enc: enc)
    }

    func symbolBounds(_ n: EvalNode) -> CGRect? {
        guard
            let s = symbolRasters.sprite(
                n.str("symbol", Schema.defaultSymbol), project: currentAssets?.deletingLastPathComponent())
        else { return nil }
        let e = SymbolRasterCache.extent(s, size: n.num("size", 200))
        return CGRect(x: -e.width / 2, y: -e.height / 2, width: e.width, height: e.height)
    }
}
