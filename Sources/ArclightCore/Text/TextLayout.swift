import CoreText
import Foundation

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
        var x: CGFloat
        var baseline: CGFloat
        let advance: CGFloat
        let char: Int
        fileprivate(set) var word: Int
        let line: Int
        var run: Int = 0
        var opacity: Double = 1
        var accent: (RGBA, Double)?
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
        capHeight = CTFontGetCapHeight(base)
        self.runs = runs ?? []
        let source = attributedText(
            text, base: base, fontName: fontName, size: size, tabular: tabular, tracking: tracking)
        let ascent = CTFontGetAscent(base), descent = CTFontGetDescent(base)
        var wordIdx = -1
        for piece in Self.linePieces(source, maxWidth: maxWidth) {
            let baseline = capHeight + CGFloat(lines.count) * size * lineHeight
            appendGlyphs(piece, baseline: baseline, align: align, wordIdx: &wordIdx)
            lines.append(Line(top: baseline - ascent, bottom: baseline + descent))
        }
        alignVertically(valign)
        measureUnits()
        measureInkGap()
    }

    private func attributedText(
        _ text: String, base: CTFont, fontName: String, size: CGFloat, tabular: Bool, tracking: CGFloat
    ) -> NSAttributedString {
        if !runs.isEmpty {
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
            return m
        } else {
            return NSAttributedString(
                string: text,
                attributes: [
                    NSAttributedString.Key(kCTFontAttributeName as String): base,
                    Self.kernAttribute: tracking,
                ])
        }
    }

    private static func linePieces(_ source: NSAttributedString, maxWidth: CGFloat) -> [NSAttributedString] {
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
        return pieces
    }

    /// Core Text indexes the source by UTF-16 offset. Walk it in logical
    /// order for word IDs even when the glyph runs are right-to-left.
    private mutating func appendGlyphs(
        _ piece: NSAttributedString, baseline: CGFloat, align: String, wordIdx: inout Int
    ) {
        let line = lines.count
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
        var wordOf = [Int](repeating: 0, count: units.count)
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
                guard units.indices.contains(si), !Self.isSpace(units[si]) else { continue }
                let g = Glyph(
                    font: font, glyph: gl[k], x: offset + pos[k].x, baseline: baseline,
                    advance: adv[k].width, char: glyphs.count, word: wordOf[si], line: line,
                    run: runIdx)
                glyphs.append(g)
            }
        }
    }

    private mutating func alignVertically(_ valign: String) {
        guard let first = lines.first, let last = lines.last else { return }
        let shift: CGFloat
        switch valign {
        case "middle": shift = -(first.top + (last.bottom - first.top) / 2)
        case "bottom": shift = -last.bottom
        default: shift = 0
        }
        if shift != 0 {
            for i in glyphs.indices { glyphs[i].baseline += shift }
            lines = lines.map { Line(top: $0.top + shift, bottom: $0.bottom + shift) }
        }
        height = (lines.last?.bottom ?? 0) - (lines.first?.top ?? 0)
    }

    private struct Span {
        var left: CGFloat
        var right: CGFloat
        let baseline: CGFloat

        init(_ glyph: Glyph) {
            left = glyph.x
            right = glyph.x + glyph.advance
            baseline = glyph.baseline
        }

        mutating func include(_ glyph: Glyph) {
            left = min(left, glyph.x)
            right = max(right, glyph.x + glyph.advance)
        }

        func center(capHeight: CGFloat) -> CGPoint {
            CGPoint(x: (left + right) / 2, y: baseline - capHeight / 2)
        }
    }

    private mutating func measureUnits() {
        var characters = [Int: CGPoint](minimumCapacity: glyphs.count)
        var words: [Int: Span] = [:]
        var rows: [Int: Span] = [:]
        for g in glyphs {
            characters[g.char] = Span(g).center(capHeight: capHeight)
            words[g.word, default: Span(g)].include(g)
            rows[g.line, default: Span(g)].include(g)
        }
        // A source word can yield no visible glyphs. Compress only those
        // gaps, preserving logical word order and explicit empty line indices.
        if let last = words.keys.max(), last != words.count - 1 {
            let ordered = words.sorted { $0.key < $1.key }.enumerated()
            let remap = Dictionary(uniqueKeysWithValues: ordered.map { ($1.key, $0) })
            for i in glyphs.indices {
                if let index = remap[glyphs[i].word] { glyphs[i].word = index }
            }
            words = Dictionary(uniqueKeysWithValues: ordered.map { ($0, $1.value) })
        }
        unitCount = ["char": characters.count, "word": words.count, "line": rows.count]
        unitCenter = [
            "char": characters,
            "word": words.mapValues { $0.center(capHeight: capHeight) },
            "line": rows.mapValues { $0.center(capHeight: capHeight) },
        ]
    }

    private mutating func measureInkGap() {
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
