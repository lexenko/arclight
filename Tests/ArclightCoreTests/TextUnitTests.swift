import CoreText
import Testing

@testable import ArclightCore

@Suite struct TextUnitTests {
    @Test func animationCentersUseTheActualAlignedGlyphExtents() throws {
        for alignment in ["left", "center", "right"] {
            for vertical in ["top", "middle", "bottom"] {
                let layout = TextLayout(
                    text: "", fontName: "Helvetica", size: 28, tracking: -0.5, lineHeight: 1.2, align: alignment,
                    maxWidth: 155, valign: vertical,
                    runs: [.init(text: "A\tB\n\nאבג 123\n"), .init(text: "e\u{301} 中文 👋", size: 22, bold: true)])
                #expect(layout.lines.count >= 4)
                #expect(layout.unitCenter["line"]?[1] == nil)
                #expect(layout.glyphs.map(\.char) == Array(layout.glyphs.indices))
                for mode in ["char", "word", "line"] {
                    let groups = Dictionary(grouping: layout.glyphs) { layout.unit($0, mode) }
                    #expect(layout.unitCount[mode] == groups.count)
                    if mode == "word" { #expect(groups.keys.sorted() == Array(0..<groups.count)) }
                    for (id, glyphs) in groups {
                        let center = try #require(layout.unitCenter[mode]?[id])
                        let minX = try #require(glyphs.map(\.x).min())
                        let maxX = try #require(glyphs.map { $0.x + $0.advance }.max())
                        #expect(center.x == (minX + maxX) / 2)
                        #expect(glyphs.allSatisfy { center.y == $0.baseline - layout.capHeight / 2 })
                    }
                }
            }
        }
    }

    @Test func emptyLinesKeepTheirHeightWithoutAddingRevealUnits() {
        let layout = TextLayout(
            text: "\n\t \n", fontName: "Helvetica", size: 36, tracking: 0, lineHeight: 1, align: "center",
            valign: "middle")
        #expect(layout.lines.count == 3)
        #expect(layout.height > 72)
        #expect(layout.unitCount == ["char": 0, "word": 0, "line": 0])
        #expect(layout.unitCenter.values.allSatisfy { $0.isEmpty })
        #expect(layout.minInkGap.isInfinite)
    }
}
