import CoreGraphics
import Foundation
import Testing
import simd

@testable import ArclightCore
@testable import ArclightEditor

@Suite struct TextMotionTests {
    private let ev = Evaluator()

    private func node(
        _ a: String = "STAY HERE", _ b: String = "STAY CLOSE", by: String = "word", align: String = "left"
    ) -> Node {
        Node(
            id: "line", type: "text",
            props: [
                "font": .value("Helvetica-Bold"), "size": .value(46), "align": .value(.string(align)),
                "x": .value(30), "y": .value(76), "color": .value("#FFFFFF"),
                "text": .keys([Keyframe(t: 0, v: .string(a)), Keyframe(t: 1, v: .string(b))]),
                "textChange": .value(["by": .string(by), "duration": 0.5]),
            ])
    }

    private func sample(_ n: Node, _ t: Double) -> EvalNode {
        ev.evaluate(ArclightCore.Scene(id: "s", duration: 5, nodes: [n]), T: t)[0]
    }

    private func layout(_ n: Node, _ t: Double) -> TextLayout {
        TextLayoutInput(sample(n, t), evaluator: ev).layout()
    }

    @Test func commonWordHoldsItsBaselineAndUnmatchedWordsExchange() {
        let title = node()
        let before = layout(title, 0.5)
        let middle = layout(title, 0.75)
        let after = layout(title, 1)
        #expect(before.glyphs.count == 8 && after.glyphs.count == 9)
        let retained = middle.glyphs.filter { $0.opacity == 1 }
        #expect(retained.map(\.glyph) == Array(before.glyphs.prefix(4)).map(\.glyph))
        #expect(retained.map(\.x) == Array(before.glyphs.prefix(4)).map(\.x))
        #expect(retained.map(\.baseline) == Array(before.glyphs.prefix(4)).map(\.baseline))
        #expect(middle.glyphs.filter { $0.opacity == 0.5 }.count == 9)
        #expect(middle.glyphs[4].baseline < before.glyphs[4].baseline)
        #expect(middle.glyphs.last!.baseline > after.glyphs.last!.baseline)
        let suffix = node("GO NOW", "START NOW", align: "right")
        #expect(
            layout(suffix, 0.8).glyphs.filter { $0.opacity == 1 }.map(\.x)
                == Array(layout(suffix, 1).glyphs.suffix(3)).map(\.x))
    }

    @Test func repeatedLettersAreMatchedOnceAndUnchangedWordsHavePriority() {
        let title = node("LEVEL", "LEVER", by: "char")
        let middle = layout(title, 0.75)
        #expect(middle.glyphs.filter { $0.opacity == 1 }.count == 4)
        #expect(middle.glyphs.count == 6)
        let repeatWord = node("SEE SEE", "SEE", by: "char", align: "right")
        #expect(
            layout(repeatWord, 0.8).glyphs.filter { $0.opacity == 1 }.map(\.x) == layout(repeatWord, 1).glyphs.map(\.x))
        let suffix = node("BRIGHT LIGHT", "LIGHT", by: "char", align: "right")
        let steady = layout(suffix, 0.75).glyphs.filter { $0.opacity == 1 }
        #expect(steady.map(\.x) == layout(suffix, 1).glyphs.map(\.x))
        let rearranged = layout(node("LISTEN", "SILENT", by: "char"), 0.75)
        #expect(rearranged.glyphs.count == 6 && rearranged.glyphs.allSatisfy { $0.opacity == 1 })
    }

    @Test func crossingLettersTakeDistinctPathsThroughoutTheMove() {
        let n = node("LISTEN", "SILENT", by: "char", align: "center")
        for frame in 0...30 {
            let current = layout(n, 0.5 + Double(frame) / 60)
            let rects = current.glyphs.compactMap { current.inkRect($0) }
            #expect(rects.count == 6)
            for i in rects.indices {
                for j in rects.indices where j > i {
                    #expect(!rects[i].intersects(rects[j]), "Frame \(frame), glyphs \(i) and \(j)")
                }
            }
        }
    }

    @Test func heldKeysAreLiteralAndAccentKeysDoNotBleedIntoTheirNeighbors() throws {
        var n = node("red", "blue")
        n.props["text"] = .keys([Keyframe(t: 0, v: "red"), Keyframe(t: 1, v: "blue", ease: .hold)])
        #expect(layout(n, 0.85).glyphs.count == 3)
        #expect(layout(n, 1).glyphs.count == 4)
        for (id, time) in [("wordLift", 1.0), ("inkSweep", 2), ("letterRipple", 3)] {
            let preset = try #require(AnimationPresets.preset(id))
            n.props.merge(preset.make(n, time, 30)) { _, new in new }
        }
        #expect(n.props["textAccent"]?.keyCount == 3)
        #expect(layout(n, 1.4).glyphs.allSatisfy { $0.accent == nil })
        #expect(layout(n, 2.4).glyphs.contains { $0.accent != nil })
        #expect(layout(n, 3.4).glyphs.allSatisfy { $0.accent == nil })
    }

    @Test func unchangedCopyCanMoveOrChangeColorWithoutDisappearing() throws {
        for id in ["wordLift", "letterRipple", "inkSweep"] {
            var n = node("SAME LINE", "SAME LINE")
            let preset = try #require(AnimationPresets.preset(id))
            let edits = preset.make(n, 1, 30)
            #expect(edits["text"] == nil && edits["reveal"] == nil)
            n.props.merge(edits) { _, new in new }
            let a = layout(n, 1), b = layout(n, 1.4), c = layout(n, 1.81)
            #expect(a.glyphs.map(\.baseline) == c.glyphs.map(\.baseline))
            #expect(b.glyphs.allSatisfy { $0.opacity == 1 })
            #expect(a.glyphs.map(\.x) == b.glyphs.map(\.x))
            if id == "inkSweep" {
                #expect(b.glyphs.contains { $0.accent != nil })
                #expect(a.visibleInk == b.visibleInk)
            } else {
                #expect(layout(n, 1.2).glyphs[0].baseline < a.glyphs[0].baseline)
            }
        }
    }

    @Test func localClockAndExplicitCutsRespectKeysAndRuns() throws {
        var n = node("A", "B\nC")
        n.start = 1
        let mid = layout(n, 1.75)
        #expect(mid.lines.count == 2 && mid.glyphs.count == 3)
        var geometry = LayoutGeometry(assets: nil)
        let ink = try geometry.ink(sample(n, 1.75), evaluator: ev)
        #expect(ink.rows.count == 2)
        n.props["textChange"] = .value(false)
        #expect(layout(n, 1.99).glyphs.count == 1)
        #expect(layout(n, 2).glyphs.count == 2)
        n.props["runs"] = .value([["text": "exact", "bold": true]])
        n.props["textChange"] = .value(["by": "word"])
        #expect(layout(n, 1.75).glyphs.allSatisfy { $0.opacity == 1 })
        #expect(!TextChangeEdit.supports(n))
    }

    @Test func inspectorInsertsWithinLayerWithoutReplacingTheNextCue() throws {
        var n = node()
        n.start = 1
        let edit = try #require(TextChangeEdit(n, at: 1.7, duration: 4, fps: 30))
        let props = edit.properties(next: "STAY STILL", by: "char")
        #expect(edit.before == "STAY HERE")
        #expect(edit.start == 0.7 && edit.end < 1)
        #expect(props["text"]?.keyCount == 4)
        #expect(props["text"]?.rawValue(at: edit.end) == "STAY STILL")
        #expect(props["text"]?.rawValue(at: 1) == "STAY CLOSE")
        #expect(props["textChange"]?.json["duration"] == 0.5)
        #expect(edit.properties(next: edit.before, by: "word").isEmpty)
        #expect(TextChangeEdit(n, at: 1.97, duration: 4, fps: 30) == nil)
        n.props["text"] = .expr("T")
        #expect(!TextChangeEdit.supports(n))
    }

    @Test(.requiresMetal) func renderedPrefixIsPixelStableThroughTheChange() throws {
        let r = try Renderer()
        let s = ArclightCore.Scene(id: "s", duration: 3, nodes: [node()])
        let project = Project(name: "Motion", size: [540, 220])
        func pixels(_ t: Double, x: Int, length: Int) throws -> Data {
            let img = try r.image(scene: s, project: project, assets: nil, time: t, scale: 1)
            let data = try #require(img.dataProvider?.data) as Data
            var result = Data()
            for y in 0..<img.height {
                let start = y * img.bytesPerRow + x * 4
                result.append(data[start..<(start + length * 4)])
            }
            return result
        }
        let before = try pixels(0.4, x: 0, length: 150)
        for t in [0.6, 0.75, 0.9, 1.1] {
            let prefix = try pixels(t, x: 0, length: 150)
            #expect(prefix == before)
        }
        let old = try pixels(0, x: 158, length: 225)
        let change = try pixels(0.75, x: 158, length: 225)
        let new = try pixels(1, x: 158, length: 225)
        #expect(old != change && change != new && old != new)
    }
}
