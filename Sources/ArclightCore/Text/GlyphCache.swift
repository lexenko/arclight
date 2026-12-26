import CoreText
import Foundation
import Metal

final class GlyphCache {
    struct Entry {
        let texture: MTLTexture
        let ox: CGFloat, oy: CGFloat
        let w: Int, h: Int
        let scale: CGFloat
    }

    let device: MTLDevice
    // Core Text font identity also covers variations and the font matrix.
    private struct Key: Hashable {
        let font: CTFont
        let raster: CGFloat
        let glyph: CGGlyph
    }
    private var cache: [Key: Entry?] = [:]
    private var cachedBytes = 0

    init(device: MTLDevice) { self.device = device }

    func get(font: CTFont, glyph: CGGlyph, pixelScale: CGFloat, rasterLimit: CGFloat = .infinity) -> Entry? {
        guard pixelScale.isFinite, rasterLimit > 0 else { return nil }
        let q = pow(1.05, (log(max(pixelScale, 0.05)) / log(1.05)).rounded())
        let size = CTFontGetSize(font)
        let raster = min(rasterLimit, max(1, (size * q).rounded()))
        guard size.isFinite, size > 0, raster.isFinite else { return nil }
        let key = Key(font: font, raster: raster, glyph: glyph)
        if let e = cache[key] { return e }
        // A moving camera and projector can each request many raster sizes of the same glyph.
        // Encoded draws retain their textures when the cache turns over.
        if cachedBytes >= 128 * 1024 * 1024 || cache.count >= 4096 {
            cache.removeAll(keepingCapacity: true)
            cachedBytes = 0
        }
        let f = CTFontCreateCopyWithAttributes(font, raster, nil, nil)
        var g = glyph
        let r = CTFontGetBoundingRectsForGlyphs(f, .default, &g, nil, 1)
        guard r.width > 0, r.height > 0 else { cache[key] = .some(nil); return nil }
        let pad: CGFloat = 2
        guard let w = Int(exactly: ceil(r.width + pad * 2)), let h = Int(exactly: ceil(r.height + pad * 2)),
            let ctx = CoverageMask.context(width: w, height: h)
        else { return nil }
        ctx.setShouldSmoothFonts(false)
        let ox = floor(r.minX - pad), oy = floor(r.minY - pad)
        var p = CGPoint(x: -ox, y: -oy)
        CTFontDrawGlyphs(f, &g, &p, 1, ctx)

        guard let tex = CoverageMask.texture(ctx, device: device) else { return nil }
        let e = Entry(texture: tex, ox: ox, oy: oy, w: w, h: h, scale: raster / size)
        cachedBytes += tex.allocatedSize
        cache[key] = e
        return e
    }
}
