import CoreGraphics
import Foundation
import Testing
import simd

@testable import ArclightCore

@Suite struct TextBaselineTests {
    private let project = Project(name: "Curve", size: [400, 260])
    private let arch: JSONValue = ["from": [20, 220], "c1": [70, 40], "c2": [330, 40], "to": [380, 220]]

    private func title(_ overrides: [String: JSONValue] = [:]) -> Node {
        let values: [String: JSONValue] = [
            "text": "H", "font": "Helvetica-Bold", "size": 72, "color": "#FFFFFF",
            "align": "center", "valign": "middle", "baseline": arch,
        ]
        return Node(id: "title", type: "text", props: values.merging(overrides) { _, x in x }.mapValues(Prop.value))
    }

    private func scene(_ nodes: [Node]) -> Scene {
        var s = Scene(id: "scene", duration: 3, nodes: nodes)
        s.background = .value("#000000")
        return s
    }

    private func baseline(_ n: Node, _ t: Double = 0) -> TextBaseline? {
        let ev = Evaluator()
        let sample = ev.evaluate(scene([n]), T: t)[0]
        return TextBaseline(sample, layout: TextLayoutInput(sample, evaluator: ev).layout())
    }

    @Test func distanceIsIndependentOfControlSpacingAndExtendsAlongTangents() throws {
        let path: JSONValue = [
            "from": [40, 25], "c1": [40, 25], "c2": [40, 25], "to": [40, 325],
            "offset": ["k": [[0, -40], [2, 60]]],
        ]
        for (align, origin) in [("left", 0), ("center", 150), ("right", 300)] {
            let n = title(["baseline": path, "align": .string(align)])
            #expect(Schema.check(n).isEmpty)
            let b = try #require(baseline(n, 1))
            #expect(abs(b.length - 300) < 0.01)
            #expect(b.samples.count * MemoryLayout<SIMD4<Float>>.stride <= 4096)
            for x: Float in [-400, -50, 0, 70, 400] {
                let p = b.map(SIMD2(x, 5), pivot: 0)
                #expect(simd_distance(p, SIMD2(35, 35 + Float(origin) + x)) < 0.01)
            }
        }
    }

    @Test func curveMorphsWithoutReshapingOrLosingTheFirstBaseline() throws {
        var n = title(["valign": "top", "text": "Hi\nHi"])
        let low: JSONValue = ["from": [20, 220], "c1": [70, 220], "c2": [330, 220], "to": [380, 220]]
        n.props["baseline"] = .keys([Keyframe(t: 0, v: low), Keyframe(t: 2, v: arch)])
        let scene = scene([n])
        #expect(Validator.validate(scene).isEmpty)
        #expect(try JSONDecoder().decode(Scene.self, from: JSONEncoder().encode(scene)) == scene)
        let ev = Evaluator()
        let first = TextLayoutInput(ev.evaluate(scene, T: 0)[0], evaluator: ev)
        let second = TextLayoutInput(ev.evaluate(scene, T: 2)[0], evaluator: ev)
        #expect(first == second)
        let layout = first.layout()
        for (time, y): (Double, Float) in [(0, 220), (1, 152.5), (2, 85)] {
            let b = try #require(baseline(n, time))
            for g in layout.glyphs {
                let p = b.map(SIMD2(0, Float(g.baseline)), pivot: 0)
                #expect(simd_distance(p, SIMD2(200, y + 79.2 * Float(g.line))) < 0.01)
            }
        }
        #expect(!Schema.check(title(["baseline": ["c1": [1, 2, 3]]])).isEmpty)
        #expect(!Schema.check(title(["baseline": ["bend": "word"]])).isEmpty)
    }

    // Bounds of pixels where one BGRA channel clears the threshold.
    private func ink(_ image: CGImage, channel: Int = 1) -> CGRect {
        let bytes = image.dataProvider!.data!
        defer { withExtendedLifetime(bytes) {} }
        let pixels = CFDataGetBytePtr(bytes)!
        var x0 = image.width, x1 = -1, y0 = image.height, y1 = -1
        for y in 0..<image.height {
            let row = pixels + y * image.bytesPerRow
            for x in 0..<image.width where row[4 * x + channel] > 127 {
                x0 = min(x0, x); x1 = max(x1, x); y0 = min(y0, y); y1 = max(y1, y)
            }
        }
        guard x1 >= x0 else { return .null }
        return CGRect(x: x0, y: y0, width: x1 - x0 + 1, height: y1 - y0 + 1)
    }

    @Test func parallelArchesKeepTheirNegativeSpaceButCrossingTypeStillReportsAnOverlap() throws {
        let top = title(["text": "MMMMMMMMMMMM", "size": 30])
        var lower = Node(id: "lower", type: "text", props: top.props)
        lower.props["text"] = .value("NNNNNNNNNNNN")
        lower.props["y"] = .value(44)
        let ev = Evaluator()
        let samples = ev.evaluate(scene([top, lower]), T: 1)
        let a = try #require(SceneCritic.screenBounds(samples[0], evaluator: ev))
        let b = try #require(SceneCritic.screenBounds(samples[1], evaluator: ev))
        #expect(a.intersection(b).height > a.height * 0.15)
        func overlaps() -> Bool {
            SceneCritic.analyze(scene([top, lower]), project: project).contains { $0.message.contains("overlaps") }
        }
        #expect(!overlaps())
        lower.props["y"] = .value(7)
        #expect(overlaps())
        lower.props["baseline"] = .value(false)
        lower.props["x"] = .value(200)
        lower.props["y"] = .value(124)
        #expect(overlaps())
    }

    @Test(.requiresMetal) func bendsInsideOneGlyphAndTracksRenderedBoundsAtBothScales() throws {
        let r = try Renderer()
        let s = scene([title(["text": "—", "size": 200])])
        var rigid = s
        var path = arch.object!
        path["bend"] = false
        rigid.nodes[0].props["baseline"] = .value(.object(path))
        let n = r.evaluator.evaluate(s, T: 0)[0]
        let bounds = try #require(r.localBounds(n))
        let transformed = SceneCritic.transformRect(bounds, matrix: n.world)
        #expect(transformed == SceneCritic.screenBounds(n, evaluator: r.evaluator))
        for scale in [1.0, 2.0] {
            let swept = ink(try r.image(scene: s, project: project, assets: nil, time: 0, scale: scale))
            let straight = ink(try r.image(scene: rigid, project: project, assets: nil, time: 0, scale: scale))
            #expect(!straight.isNull)
            #expect(swept.height > straight.height + 12 * scale)
            #expect(bounds.insetBy(dx: -2, dy: -2).contains(swept.applying(.init(scaleX: 1 / scale, y: 1 / scale))))
        }
    }

    @Test(.requiresMetal) func followsArcOnSeekAndKeepsRunColourThroughMaskedReveal() throws {
        let r = try Renderer()
        var path = arch.object!
        path["offset"] = ["k": [[0, -110], [2, 110]]]
        let s = scene([
            title([
                "baseline": .object(path),
                "runs": [["text": "H", "color": "#FF0000"], ["text": "H", "color": "#0000FF"]],
                "reveal": ["mask": true, "duration": 0.2, "from": ["y": 140, "opacity": 1]],
            ])
        ])
        func frame(_ t: Double) throws -> CGImage { try r.image(scene: s, project: project, assets: nil, time: t) }
        let center = try frame(1)
        #expect(try ink(frame(0), channel: 2).isNull)
        let red = ink(center, channel: 2), blue = ink(center, channel: 0)
        #expect(!red.isNull && !blue.isNull && red.maxX < blue.minX)
        let moved = try ink(frame(2), channel: 2)
        #expect(moved.midX > red.midX + 90 && moved.midY > red.midY + 4)
        #expect(try frame(1).dataProvider!.data! as Data == center.dataProvider!.data! as Data)
        #expect(r.layouts.count == 1)
    }

    @Test(.requiresMetal) func isolatedEffectsKeepInkOutsideTheSettledRevealBounds() throws {
        let r = try Renderer()
        var n = title(["reveal": ["from": ["y": 105, "rotation": 25, "opacity": 1], "duration": 1]])
        let plain = ink(try r.image(scene: scene([n]), project: project, assets: nil, time: 0))
        n.props["grain"] = .value(["amount": 0.005, "rate": 0])
        let isolated = ink(try r.image(scene: scene([n]), project: project, assets: nil, time: 0))
        #expect(plain.minY > 140 && !isolated.isNull)
        #expect(isolated.insetBy(dx: -1, dy: -1).contains(plain))
    }

    @Test(.requiresMetal) func touchingLettersWorkAsAMatteAndWriteMatchingWorldDepth() throws {
        let r = try Renderer()
        let text = title(["text": "HHH", "tracking": -17])
        let fill = Node(
            id: "back", type: "shape",
            props: [
                "fill": .value("#00FF00"), "x": .value(200), "y": .value(130), "width": .value(900),
                "height": .value(600), "mask": .value(["node": "title"]),
            ])
        #expect(r.glyphsTouch(r.evaluator.evaluate(scene([text]), T: 0)[0], pxScale: 1))
        let masked = try r.image(scene: scene([text, fill]), project: project, assets: nil, time: 0)
        let bounds = ink(masked)
        #expect(bounds.width > 90 && bounds.minY < 80 && ink(masked, channel: 2).isNull)
        var card = text, back = fill
        card.props["3d"] = .value(true)
        back.props["mask"] = nil
        back.props["3d"] = .value(true)
        back.props["z"] = .value(120)
        back.props["fill"] = .value("#FF0000")
        let world = try r.image(scene: scene([card, back]), project: project, assets: nil, time: 0)
        let lit = ink(world)
        #expect(lit.width > 90 && bounds.insetBy(dx: -2, dy: -2).contains(lit))
        #expect(ink(world, channel: 2).width == 400)
    }

    @Test(.requiresMetal) func absentDisabledAndCollapsedPathsUseTheSameLegacyPixels() throws {
        let r = try Renderer()
        var n = title(["x": 160, "y": 120])
        n.props["baseline"] = nil
        func pixels(_ n: Node) throws -> Data {
            try r.image(scene: scene([n]), project: project, assets: nil, time: 0).dataProvider!.data! as Data
        }
        let original = try pixels(n)
        for path: JSONValue in [false, ["from": [8, 5], "to": [8, 5]], ["offset": .number(1e200)]] {
            n.props["baseline"] = .value(path)
            #expect(baseline(n) == nil)
            #expect(try pixels(n) == original)
        }
    }

    @Test(.requiresMetal) func aProjectedShadowUsesTheCurvedGlyphSilhouette() throws {
        let r = try Renderer()
        let wall = Node(
            id: "wall", type: "box",
            props: [
                "size": .value([700, 450, 4]), "x": .value(200), "y": .value(130), "z": .value(110),
                "shade": .value(0), "color": .value("#AAAAAA"),
            ])
        let lamp = Node(
            id: "key", type: "light",
            props: [
                "x": .value(80), "y": .value(85), "z": .value(-100), "target": .value([200, 85, 0]),
                "range": .value(800), "intensity": .value(3), "projector": .value(["width": 0]),
            ])
        var s = scene([wall, lamp])
        s.ambientSky = .value("#000000")
        s.ambientGround = .value("#000000")
        let lit = try r.image(scene: s, project: project, assets: nil, time: 0)
        s.nodes.append(title(["3d": true]))
        let cast = try r.image(scene: s, project: project, assets: nil, time: 0)
        let before = lit.dataProvider!.data!, after = cast.dataProvider!.data!
        defer { withExtendedLifetime((before, after)) {} }
        let a = CFDataGetBytePtr(before)!, b = CFDataGetBytePtr(after)!
        // Lamp aims through the glyph at (200, 85), so the wall receives it near (300, 95).
        // This area is well clear of the glyph itself. Its crossbar occludes more than its counter.
        func darkened(_ x: Int, _ y: Int) -> Int {
            Int(a[y * lit.bytesPerRow + x * 4]) - Int(b[y * cast.bytesPerRow + x * 4])
        }
        #expect((85...105).contains { darkened(300, $0) > 50 })
        #expect(darkened(300, 65) < 10)
    }
}
