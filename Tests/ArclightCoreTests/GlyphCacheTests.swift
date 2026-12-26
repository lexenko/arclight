import CoreText
import Metal
import Testing

@testable import ArclightCore

@Suite struct GlyphCacheTests {
    @Test func theSameFontNameAndSizeCanHaveDifferentGlyphTransforms() throws {
        let device = try #require(MTLCreateSystemDefaultDevice())
        let cache = GlyphCache(device: device)
        let regular = CTFontCreateWithName("Helvetica" as CFString, 60, nil)
        var scale = CGAffineTransform(scaleX: 1.75, y: 1)
        let stretched = CTFontCreateWithName("Helvetica" as CFString, 60, &scale)
        var ch: UniChar = 0x48
        var glyph: CGGlyph = 0
        #expect(CTFontGetGlyphsForCharacters(regular, &ch, &glyph, 1))
        let fresh = try #require(GlyphCache(device: device).get(font: stretched, glyph: glyph, pixelScale: 1))
        let first = try #require(cache.get(font: regular, glyph: glyph, pixelScale: 1))
        let second = try #require(cache.get(font: stretched, glyph: glyph, pixelScale: 1))
        #expect(first.w != fresh.w)
        #expect(second.w == fresh.w)
        #expect(second.ox == fresh.ox)
        let again = try #require(cache.get(font: stretched, glyph: glyph, pixelScale: 1))
        #expect(again.texture === second.texture)
    }

    @Test func invalidRasterSizesAreRejectedBeforeAllocatingAMask() throws {
        let device = try #require(MTLCreateSystemDefaultDevice())
        let cache = GlyphCache(device: device)
        let font = CTFontCreateWithName("Helvetica" as CFString, 40, nil)
        #expect(cache.get(font: font, glyph: 1, pixelScale: .nan) == nil)
        #expect(cache.get(font: font, glyph: 1, pixelScale: .infinity) == nil)
        #expect(cache.get(font: font, glyph: 1, pixelScale: 1, rasterLimit: -1) == nil)
        #expect(CoverageMask.context(width: SafeNumber.maxCanvas + 1, height: 1) == nil)
        #expect(CoverageMask.context(width: 1, height: SafeNumber.maxCanvas + 1) == nil)
    }
}
