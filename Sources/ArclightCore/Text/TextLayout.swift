import CoreText
import Foundation
import Metal

struct TextLayout {
    struct Run: Hashable {
        var text: String
        var fontName: String?
        var size: CGFloat?
        var color: RGBA?
        var bold: Bool = false
        var italic: Bool = false
        var tracking: CGFloat?
    }

    struct Glyph {
        let font: CTFont
        let glyph: CGGlyph
        let x: CGFloat
        let baseline: CGFloat
        let advance: CGFloat
        let char: Int
        let word: Int
        let line: Int
        var run: Int = 0
    }
    struct Line { let top: CGFloat; let bottom: CGFloat }

    var glyphs: [Glyph] = []
    var lines: [Line] = []
    var runs: [Run] = []
    var unitCount: [String: Int] = [:]
    var unitCenter: [String: [Int: CGPoint]] = [:]
    var width: CGFloat = 0
    var height: CGFloat = 0
    let capHeight: CGFloat
    var minInkGap: CGFloat = .infinity

    private static let runAttribute = NSAttributedString.Key("arclightRun")
    private static let kernAttribute = NSAttributedString.Key(kCTKernAttributeName as String)

    static func fontExists(_ name: String) -> Bool {
        let f = CTFontCreateWithName(name as CFString, 12, nil)
        let ps = CTFontCopyPostScriptName(f) as String
        let fam = CTFontCopyFamilyName(f) as String
        return ps == name || fam == name
    }

    static func parseRuns(_ value: JSONValue?) -> [Run]? {
        guard let items = value?.array, !items.isEmpty else { return nil }
        var runs: [Run] = []
        for item in items {
            guard let o = item.object, let text = o["text"]?.string, !text.isEmpty else { continue }
            runs.append(
                Run(
                    text: text, fontName: o["font"]?.string, size: o["size"]?.double.map { CGFloat($0) },
                    color: RGBA.parse(o["color"]), bold: o["bold"]?.bool ?? false, italic: o["italic"]?.bool ?? false,
                    tracking: o["tracking"]?.double.map { CGFloat($0) }))
        }
        return runs.isEmpty ? nil : runs
    }

    private static func makeFont(
        name: String, size: CGFloat, tabular: Bool, bold: Bool = false, italic: Bool = false
    ) -> CTFont {
        var font = CTFontCreateWithName(name as CFString, size, nil)
        if tabular {
            let feature: [CFString: Any] = [kCTFontFeatureTypeIdentifierKey: 6, kCTFontFeatureSelectorIdentifierKey: 0]
            let desc = CTFontDescriptorCreateWithAttributes(
                [kCTFontFeatureSettingsAttribute: [feature]] as CFDictionary)
            font = CTFontCreateCopyWithAttributes(font, size, nil, desc)
        }
        if bold || italic {
            var traits: CTFontSymbolicTraits = []
            if bold { traits.insert(.boldTrait) }
            if italic { traits.insert(.italicTrait) }
            if let styled = CTFontCreateCopyWithSymbolicTraits(font, size, nil, traits, traits) { font = styled }
        }
        return font
    }

    private static func isSpace(_ u: unichar) -> Bool { u == 32 || u == 9 || u == 0xA0 }

    private static func wrap(_ para: NSAttributedString, maxWidth: CGFloat) -> [NSAttributedString] {
        let ts = CTTypesetterCreateWithAttributedString(para)
        let s = para.string as NSString
        var out: [NSAttributedString] = []
        var loc = 0
        while loc < para.length {
            var count = CTTypesetterSuggestLineBreak(ts, loc, Double(maxWidth))
            if count <= 0 { count = 1 }
            if loc + count > para.length { count = para.length - loc }
            var a = loc, b = loc + count
            while b > a, isSpace(s.character(at: b - 1)) { b -= 1 }
            while a < b, isSpace(s.character(at: a)) { a += 1 }
            if a < b {
                out.append(para.attributedSubstring(from: NSRange(location: a, length: b - a)))
            } else if out.isEmpty {
                out.append(para.attributedSubstring(from: NSRange(location: loc, length: count)))
            }
            loc += count
            while loc < para.length, isSpace(s.character(at: loc)) { loc += 1 }
        }
        return out
    }

    init(
        text: String, fontName: String, size: CGFloat, tracking: CGFloat, lineHeight: CGFloat, align: String,
        tabular: Bool = false, maxWidth: CGFloat = 0, valign: String = "top", runs: [Run]? = nil
    ) {
        let base = Self.makeFont(name: fontName, size: size, tabular: tabular)
        let cap = CTFontGetCapHeight(base), asc = CTFontGetAscent(base), desc = CTFontGetDescent(base)
        capHeight = cap
        let runs = runs.flatMap { $0.isEmpty ? nil : $0 }
        self.runs = runs ?? []

        let source: NSAttributedString
        if let runs {
            let m = NSMutableAttributedString()
            for (i, r) in runs.enumerated() {
                let f = Self.makeFont(
                    name: r.fontName ?? fontName, size: r.size ?? size, tabular: tabular, bold: r.bold,
                    italic: r.italic)
                m.append(
                    NSAttributedString(
                        string: r.text,
                        attributes: [
                            NSAttributedString.Key(kCTFontAttributeName as String): f,
                            Self.kernAttribute: r.tracking ?? tracking,
                            Self.runAttribute: i,
                        ]))
            }
            source = m
        } else {
            source = NSAttributedString(
                string: text,
                attributes: [
                    NSAttributedString.Key(kCTFontAttributeName as String): base,
                    Self.kernAttribute: tracking,
                ])
        }

        var pieces: [NSAttributedString] = []
        let ns = source.string as NSString
        var start = 0
        while true {
            let found = ns.range(of: "\n", options: [], range: NSRange(location: start, length: ns.length - start))
            let end = found.location == NSNotFound ? ns.length : found.location
            let para = source.attributedSubstring(from: NSRange(location: start, length: end - start))
            if maxWidth > 0, para.length > 0 {
                pieces.append(contentsOf: Self.wrap(para, maxWidth: maxWidth))
            } else {
                pieces.append(para)
            }
            if found.location == NSNotFound { break }
            start = found.location + 1
        }

        var charIdx = 0, wordIdx = -1
        var bounds: [String: [Int: (CGFloat, CGFloat, CGFloat)]] = ["char": [:], "word": [:], "line": [:]]

        for (li, piece) in pieces.enumerated() {
            let baseline = cap + CGFloat(li) * size * lineHeight
            lines.append(Line(top: baseline - asc, bottom: baseline + desc))
            let ctLine = CTLineCreateWithAttributedString(piece)
            var w = CGFloat(CTLineGetTypographicBounds(ctLine, nil, nil, nil))
            let lineText = piece.string
            if !lineText.isEmpty {
                let kern = piece.attribute(Self.kernAttribute, at: piece.length - 1, effectiveRange: nil) as? NSNumber
                w -= CGFloat(kern?.doubleValue ?? 0)
            }
            width = max(width, w)
            let offset: CGFloat = align == "center" ? -w / 2 : align == "right" ? -w : 0

            let units = Array(lineText.utf16)
            var wordOf = [Int](repeating: 0, count: units.count + 1)
            var inWord = false
            for (k, u) in units.enumerated() {
                let space = Self.isSpace(u)
                if !space && !inWord { wordIdx += 1 }
                inWord = !space
                wordOf[k] = wordIdx
            }

            for run in CTLineGetGlyphRuns(ctLine) as! [CTRun] {
                let n = CTRunGetGlyphCount(run)
                guard n > 0 else { continue }
                let attrs = CTRunGetAttributes(run) as NSDictionary
                let font = attrs[kCTFontAttributeName as String] as! CTFont
                let runIdx = attrs[Self.runAttribute.rawValue] as? Int ?? 0
                var gl = [CGGlyph](repeating: 0, count: n), pos = [CGPoint](repeating: .zero, count: n)
                var adv = [CGSize](repeating: .zero, count: n), idx = [CFIndex](repeating: 0, count: n)
                CTRunGetGlyphs(run, CFRange(location: 0, length: n), &gl)
                CTRunGetPositions(run, CFRange(location: 0, length: n), &pos)
                CTRunGetAdvances(run, CFRange(location: 0, length: n), &adv)
                CTRunGetStringIndices(run, CFRange(location: 0, length: n), &idx)
                for k in 0..<n {
                    let si = idx[k]
                    let u = si < units.count ? units[si] : 32
                    if Self.isSpace(u) { continue }
                    let g = Glyph(
                        font: font, glyph: gl[k], x: offset + pos[k].x, baseline: baseline,
                        advance: adv[k].width, char: charIdx, word: wordOf[min(si, units.count)], line: li,
                        run: runIdx)
                    glyphs.append(g)
                    for (mode, unit) in [("char", g.char), ("word", g.word), ("line", g.line)] {
                        let b = bounds[mode]![unit] ?? (g.x, g.x + g.advance, baseline)
                        bounds[mode]![unit] = (min(b.0, g.x), max(b.1, g.x + g.advance), baseline)
                    }
                    charIdx += 1
                }
            }
        }
        let wordIds = Array(Set(glyphs.map(\.word))).sorted()
        let remap = Dictionary(uniqueKeysWithValues: wordIds.enumerated().map { ($1, $0) })
        glyphs = glyphs.map {
            Glyph(
                font: $0.font, glyph: $0.glyph, x: $0.x, baseline: $0.baseline, advance: $0.advance,
                char: $0.char, word: remap[$0.word]!, line: $0.line, run: $0.run)
        }
        var wb: [Int: (CGFloat, CGFloat, CGFloat)] = [:]
        for (old, b) in bounds["word"]! { if let n = remap[old] { wb[n] = b } }
        bounds["word"] = wb

        var shift: CGFloat = 0
        if let first = lines.first, let last = lines.last {
            switch valign {
            case "middle": shift = -(first.top + (last.bottom - first.top) / 2)
            case "bottom": shift = -last.bottom
            default: break
            }
        }
        if shift != 0 {
            glyphs = glyphs.map {
                Glyph(
                    font: $0.font, glyph: $0.glyph, x: $0.x, baseline: $0.baseline + shift, advance: $0.advance,
                    char: $0.char, word: $0.word, line: $0.line, run: $0.run)
            }
            lines = lines.map { Line(top: $0.top + shift, bottom: $0.bottom + shift) }
            for mode in bounds.keys { bounds[mode] = bounds[mode]!.mapValues { ($0.0, $0.1, $0.2 + shift) } }
        }

        for (mode, dict) in bounds {
            unitCount[mode] = dict.count
            unitCenter[mode] = dict.mapValues { CGPoint(x: ($0.0 + $0.1) / 2, y: $0.2 - cap / 2) }
        }
        height = (lines.last?.bottom ?? 0) - (lines.first?.top ?? 0)

        var prev: (line: Int, maxX: CGFloat)?
        for g in glyphs {
            var glyph = g.glyph
            let ink = CTFontGetBoundingRectsForGlyphs(g.font, .default, &glyph, nil, 1)
            guard ink.width > 0 else { continue }
            var maxX = g.x + ink.maxX
            if let p = prev, p.line == g.line {
                minInkGap = min(minInkGap, g.x + ink.minX - p.maxX)
                maxX = max(maxX, p.maxX)
            }
            prev = (g.line, maxX)
        }
    }

    func unit(_ g: Glyph, _ mode: String) -> Int { mode == "word" ? g.word : mode == "line" ? g.line : g.char }
}

final class GlyphCache {
    struct Entry {
        let texture: MTLTexture
        let ox: CGFloat, oy: CGFloat
        let w: Int, h: Int
        let scale: CGFloat
    }

    let device: MTLDevice
    private var cache: [String: Entry?] = [:]
    private var cachedBytes = 0

    init(device: MTLDevice) { self.device = device }

    func get(font: CTFont, glyph: CGGlyph, pixelScale: CGFloat, rasterLimit: CGFloat = .infinity) -> Entry? {
        let q = pow(1.05, (log(max(pixelScale, 0.05)) / log(1.05)).rounded())
        let size = CTFontGetSize(font)
        let raster = min(rasterLimit, max(1, (size * q).rounded()))
        let key = "\(CTFontCopyPostScriptName(font))|\(size)|\(raster)|\(glyph)"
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
        let w = Int(ceil(r.width + pad * 2)), h = Int(ceil(r.height + pad * 2))
        guard let ctx = CoverageMask.context(width: w, height: h) else { return nil }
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
