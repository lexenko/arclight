import CoreGraphics
import CoreText
import Foundation
import Testing

@testable import ArclightCore

@Suite struct TextLayoutTests {
    private func layout(
        _ text: String, maxWidth: CGFloat = 0, valign: String = "top", align: String = "left",
        tracking: CGFloat = 0, runs: [TextLayout.Run]? = nil
    ) -> TextLayout {
        TextLayout(
            text: text, fontName: "Helvetica-Bold", size: 100, tracking: tracking, lineHeight: 1.1, align: align,
            maxWidth: maxWidth, valign: valign, runs: runs)
    }

    private func sameGlyphs(_ a: TextLayout, _ b: TextLayout) -> Bool {
        guard a.glyphs.count == b.glyphs.count, a.lines.count == b.lines.count else { return false }
        for (x, y) in zip(a.glyphs, b.glyphs) {
            guard x.glyph == y.glyph, x.x == y.x, x.baseline == y.baseline, x.advance == y.advance,
                x.char == y.char, x.word == y.word, x.line == y.line,
                CTFontGetSize(x.font) == CTFontGetSize(y.font),
                CTFontCopyPostScriptName(x.font) == CTFontCopyPostScriptName(y.font)
            else { return false }
        }
        for (x, y) in zip(a.lines, b.lines) {
            guard x.top == y.top, x.bottom == y.bottom else { return false }
        }
        return a.width == b.width && a.height == b.height && a.minInkGap == b.minInkGap
    }

    @Test func plainLayoutIsUnchangedByNewDefaults() {
        for text in ["Hello world", "HH\nII\nXX", "", "   ", "one\ntwo\n", "II"] {
            for tracking in [CGFloat(0), 10, -5] {
                for align in ["left", "center", "right"] {
                    let old = TextLayout(
                        text: text, fontName: "Helvetica-Bold", size: 100, tracking: tracking, lineHeight: 1.1,
                        align: align)
                    let new = layout(text, align: align, tracking: tracking)
                    #expect(sameGlyphs(old, new), "text: \(text), tracking: \(tracking), align: \(align)")
                }
            }
        }
    }

    @Test func maxWidthWrapsAtWordBoundaries() {
        let hh = layout("HH").width
        let hhHh = layout("HH HH").width
        let two = layout("HH HH HH", maxWidth: hhHh + 0.5)
        #expect(two.lines.count == 2)
        #expect(abs(two.width - hhHh) < 1e-6)
        #expect(two.glyphs.count == 6)
        #expect(two.glyphs.filter { $0.line == 0 }.count == 4)
        #expect(two.glyphs.filter { $0.line == 1 }.count == 2)
        let three = layout("HH HH HH", maxWidth: hh + 0.5)
        #expect(three.lines.count == 3)
        #expect(abs(three.width - hh) < 1e-6)
    }

    @Test func maxWidthKeepsExplicitNewlines() {
        let hh = layout("HH").width
        let l = layout("HH\nHH", maxWidth: hh * 10)
        #expect(l.lines.count == 2)
        let wrapped = layout("HH HH\nHH HH", maxWidth: hh + 0.5)
        #expect(wrapped.lines.count == 4)
        #expect(wrapped.glyphs.count == 8)
    }

    @Test func overlongWordSplitsByCharacter() {
        let hh = layout("HH").width
        let l = layout("HHHHHHHH", maxWidth: hh + 0.5)
        #expect(l.lines.count == 4)
        #expect(l.glyphs.count == 8)
        #expect(l.width <= hh + 0.5 + 1e-6)
    }

    @Test func wrappingTrimsEdgeSpaces() {
        let hh = layout("HH").width
        let l = layout("HH   HH", maxWidth: hh + 0.5)
        #expect(l.lines.count == 2)
        #expect(abs(l.width - hh) < 1e-6)
        #expect(l.glyphs.count == 4)
    }

    @Test func wrappedWidthExcludesTrailingTracking() {
        let plain = layout("HH HH", tracking: 10)
        let wrapped = layout("HH HH", maxWidth: 10000, tracking: 10)
        #expect(wrapped.lines.count == 1)
        #expect(abs(wrapped.width - plain.width) < 1e-6)
        #expect(abs(plain.width - layout("HH HH").width - 40) < 1e-6)
    }

    @Test func wrappedLinesAlignPerLine() {
        let hh = layout("HH").width
        for align in ["center", "right"] {
            let l = layout("HH HH HH", maxWidth: hh + 0.5, align: align)
            for line in 0..<l.lines.count {
                let gs = l.glyphs.filter { $0.line == line }
                let left = gs.map(\.x).min()!
                let right = gs.map { $0.x + $0.advance }.max()!
                if align == "center" { #expect(abs(left + right) < 1e-6) }
                if align == "right" { #expect(abs(right) < 1e-6) }
            }
        }
    }

    @Test func valignTopKeepsCapTopAtZero() {
        let font = CTFontCreateWithName("Helvetica-Bold" as CFString, 100, nil)
        let cap = CTFontGetCapHeight(font)
        let l = layout("HH\nHH")
        #expect(abs(l.glyphs[0].baseline - cap) < 1e-9)
        #expect(abs(l.lines[0].top - (cap - CTFontGetAscent(font))) < 1e-9)
    }

    @Test func valignMiddleCentersBlockOnZero() {
        for text in ["HH", "HH\nHH\nHH"] {
            let l = layout(text, valign: "middle")
            let center = (l.lines.first!.top + l.lines.last!.bottom) / 2
            #expect(abs(center) < 1e-9)
            #expect(abs(l.height - layout(text).height) < 1e-9)
        }
    }

    @Test func valignBottomAnchorsLastLine() {
        for text in ["HH", "HH\nHH"] {
            let l = layout(text, valign: "bottom")
            #expect(abs(l.lines.last!.bottom) < 1e-9)
        }
    }

    @Test func valignShiftsGlyphsAndUnitCentersTogether() {
        let font = CTFontCreateWithName("Helvetica-Bold" as CFString, 100, nil)
        let cap = CTFontGetCapHeight(font)
        let top = layout("HH\nHH")
        let mid = layout("HH\nHH", valign: "middle")
        let shift = mid.glyphs[0].baseline - top.glyphs[0].baseline
        #expect(shift < 0)
        for (a, b) in zip(top.glyphs, mid.glyphs) {
            #expect(abs(b.baseline - a.baseline - shift) < 1e-9)
            #expect(a.x == b.x)
        }
        for line in 0..<mid.lines.count {
            let center = mid.unitCenter["line"]![line]!
            let baseline = mid.glyphs.first { $0.line == line }!.baseline
            #expect(abs(center.y - (baseline - cap / 2)) < 1e-9)
        }
    }

    @Test func parseRunsReadsResolvedJSON() {
        #expect(TextLayout.parseRuns(nil) == nil)
        #expect(TextLayout.parseRuns(.array([])) == nil)
        #expect(TextLayout.parseRuns(.string("nope")) == nil)
        #expect(TextLayout.parseRuns(.array([.object(["color": .string("#FF0000")])])) == nil)
        let runs = TextLayout.parseRuns(
            .array([
                .object(["text": .string("A"), "color": .string("#FF0000"), "bold": .bool(true)]),
                .object([
                    "text": .string("B"), "size": .number(50), "font": .string("Helvetica"),
                    "italic": .bool(true), "tracking": .number(2),
                ]),
                .object(["nope": .number(1)]),
            ]))
        #expect(runs?.count == 2)
        #expect(runs?[0] == TextLayout.Run(text: "A", color: RGBA(1, 0, 0), bold: true))
        #expect(
            runs?[1]
                == TextLayout.Run(
                    text: "B", fontName: "Helvetica", size: 50, italic: true, tracking: 2))
    }

    @Test func runsStyleGlyphsPerSpan() {
        let runs = [
            TextLayout.Run(text: "HH", color: RGBA(1, 0, 0)),
            TextLayout.Run(text: "II", fontName: "Helvetica", size: 50),
        ]
        let l = layout("ignored", runs: runs)
        #expect(l.glyphs.count == 4)
        #expect(l.glyphs[0].run == 0)
        #expect(l.glyphs[2].run == 1)
        #expect(CTFontGetSize(l.glyphs[2].font) == 50)
        #expect(CTFontCopyPostScriptName(l.glyphs[2].font) as String == "Helvetica")
        #expect(l.runs[0].color == RGBA(1, 0, 0))
        #expect(l.unitCount["char"] == 4)
        let font = CTFontCreateWithName("Helvetica-Bold" as CFString, 100, nil)
        #expect(abs(l.glyphs[2].baseline - CTFontGetCapHeight(font)) < 1e-9)
    }

    @Test func runsApplyBoldAndItalicTraits() {
        func plain(_ run: TextLayout.Run) -> TextLayout {
            TextLayout(
                text: "", fontName: "Helvetica", size: 100, tracking: 0, lineHeight: 1.1, align: "left",
                runs: [run])
        }
        let bold = plain(TextLayout.Run(text: "X", bold: true))
        #expect(CTFontCopyPostScriptName(bold.glyphs[0].font) as String == "Helvetica-Bold")
        let italic = plain(TextLayout.Run(text: "X", italic: true))
        #expect(CTFontCopyPostScriptName(italic.glyphs[0].font) as String == "Helvetica-Oblique")
    }

    @Test func runsWrapAcrossSpanBoundaries() {
        let hhHh = layout("HH HH").width
        let runs = [
            TextLayout.Run(text: "HH "), TextLayout.Run(text: "HH "), TextLayout.Run(text: "HH"),
        ]
        let l = layout("", maxWidth: hhHh + 0.5, runs: runs)
        #expect(l.lines.count == 2)
        #expect(l.glyphs.count == 6)
        #expect(l.glyphs.filter { $0.line == 1 }.allSatisfy { $0.run == 2 })
        #expect(l.glyphs.filter { $0.line == 0 }.map(\.run).contains(1))
        #expect(l.width <= hhHh + 0.5 + 1e-6)
        #expect(l.glyphs[0].x >= 0)
    }

    @Test func runsKeepWordAndCharUnits() {
        let runs = [TextLayout.Run(text: "hello "), TextLayout.Run(text: "world")]
        let l = layout("", runs: runs)
        #expect(l.unitCount["word"] == 2)
        #expect(l.unitCount["char"] == 10)
        #expect(l.unitCount["line"] == 1)
        #expect(l.glyphs.last?.word == 1)
    }

    @Test func runsRespectNewlinesAndValign() {
        let runs = [TextLayout.Run(text: "HH\n"), TextLayout.Run(text: "HH")]
        let l = layout("", valign: "bottom", runs: runs)
        #expect(l.lines.count == 2)
        #expect(abs(l.lines.last!.bottom) < 1e-9)
        #expect(l.glyphs.filter { $0.line == 1 }.allSatisfy { $0.run == 1 })
    }
}

private func textPixel(_ img: CGImage, _ x: Int, _ y: Int) -> (r: Int, g: Int, b: Int) {
    let d = CFDataGetBytePtr(img.dataProvider!.data!)!
    let i = y * img.bytesPerRow + x * 4
    return (Int(d[i + 2]), Int(d[i + 1]), Int(d[i]))
}

private func textScene(_ json: String) throws -> ArclightCore.Scene {
    try JSONDecoder().decode(ArclightCore.Scene.self, from: Data(json.utf8))
}

private func textRender(
    _ r: Renderer, _ json: String, size: [Int] = [400, 300], time: Double = 0
) throws -> CGImage {
    let proj = Project(name: "t", size: size)
    return try r.image(scene: try textScene(json), project: proj, assets: nil, time: time)
}

@Suite(.requiresMetal) struct TextRenderTests {
    private func helveticaBold(_ size: CGFloat) -> CTFont {
        CTFontCreateWithName("Helvetica-Bold" as CFString, size, nil)
    }

    @Test func maxWidthWrapsInRender() throws {
        let r = try Renderer()
        let mw =
            TextLayout(
                text: "HH HH", fontName: "Helvetica-Bold", size: 100, tracking: 0, lineHeight: 1.1, align: "left"
            ).width + 0.5
        let img = try textRender(
            r,
            """
            {"id":"s","duration":1,"background":"#000000","nodes":[
              {"id":"t","type":"text","text":"HH HH HH","font":"Helvetica-Bold","size":100,
               "maxWidth":\(mw),"x":10,"y":20,"color":"#FFFFFF"}]}
            """)
        #expect(textPixel(img, 25, 50).g > 200)
        #expect(textPixel(img, 25, 160).g > 200)
        #expect(textPixel(img, 25, 100).g < 20)
    }

    @Test func valignShiftsRenderedInk() throws {
        let r = try Renderer()
        let font = helveticaBold(100)
        let cap = CTFontGetCapHeight(font)
        func scene(_ valign: String) -> String {
            """
            {"id":"s","duration":1,"background":"#000000","nodes":[
              {"id":"t","type":"text","text":"HH","font":"Helvetica-Bold","size":100,
               "valign":"\(valign)","x":10,"y":150,"color":"#FFFFFF"}]}
            """
        }
        let top = try textRender(r, scene("top"), size: [200, 300])
        let mid = try textRender(r, scene("middle"), size: [200, 300])
        let baselineMid = TextLayout(
            text: "HH", fontName: "Helvetica-Bold", size: 100, tracking: 0, lineHeight: 1.1, align: "left",
            valign: "middle"
        ).glyphs[0].baseline
        let lowRow = Int(150 + cap - 5)
        let highRow = Int(150 + baselineMid - cap + 5)
        #expect(textPixel(top, 25, lowRow).g > 200)
        #expect(textPixel(mid, 25, lowRow).g < 20)
        #expect(textPixel(mid, 25, highRow).g > 200)
        #expect(textPixel(top, 25, highRow).g < 20)
    }

    @Test func runsRenderPerSpanColors() throws {
        let r = try Renderer()
        let img = try textRender(
            r,
            """
            {"id":"s","duration":1,"background":"#000000","nodes":[
              {"id":"t","type":"text","font":"Helvetica-Bold","size":100,"x":0,"y":0,
               "runs":[{"text":"HH","color":"#FF0000"},{"text":"II","color":"#0000FF"}]}]}
            """, size: [200, 120])
        let red = textPixel(img, 16, 40)
        let blue = textPixel(img, 158, 40)
        #expect(red.r > 150 && red.b < 80)
        #expect(blue.b > 150 && blue.r < 80)
    }

    @Test func runsRevealStillAnimates() throws {
        let r = try Renderer()
        let json = """
            {"id":"s","duration":1,"background":"#000000","nodes":[
              {"id":"t","type":"text","font":"Helvetica-Bold","size":100,"x":0,"y":0,
               "runs":[{"text":"HH","color":"#FF0000"},{"text":"II","color":"#0000FF"}],
               "reveal":{"by":"char","stagger":0,"duration":0.001,"delay":0}}]}
            """
        let shown = try textRender(r, json, size: [200, 120], time: 0.5)
        #expect(textPixel(shown, 16, 40).r > 150)
        #expect(textPixel(shown, 158, 40).b > 150)
        let hidden = try textRender(
            r, json.replacingOccurrences(of: "\"delay\":0", with: "\"delay\":10"), size: [200, 120], time: 0.5)
        #expect(textPixel(hidden, 16, 40).r < 20)
        #expect(textPixel(hidden, 158, 40).b < 20)
    }
}
