import CoreGraphics
import Foundation
import Testing
import simd

@testable import ArclightCore

private struct Px {
    var r: Int, g: Int, b: Int, a: Int
}

private func pixel(_ img: CGImage, _ x: Int, _ y: Int) -> Px {
    let d = CFDataGetBytePtr(img.dataProvider!.data!)!
    let i = y * img.bytesPerRow + x * 4
    return Px(r: Int(d[i + 2]), g: Int(d[i + 1]), b: Int(d[i]), a: Int(d[i + 3]))
}

@Suite(.serialized, .requiresMetal) struct MotionEngineTests {
    private static let project = Project(name: "motion", size: [200, 100])

    private func scene(_ json: String) throws -> ArclightCore.Scene {
        try JSONDecoder().decode(ArclightCore.Scene.self, from: Data(json.utf8))
    }

    private func render(_ json: String, time: Double = 0) throws -> CGImage {
        try Renderer().image(scene: try scene(json), project: Self.project, assets: nil, time: time)
    }

    // MARK: - Group precompositing

    @Test func plainGroupStillPassesThroughUnchanged() throws {
        let grouped = try render(
            """
            {"id":"s","duration":1,"background":"#000000","nodes":[
              {"id":"g","type":"group"},
              {"id":"r","type":"shape","parent":"g","shape":"rect","width":40,"height":40,"x":100,"y":50,"fill":"#FFFFFF"}]}
            """)
        let plain = try render(
            """
            {"id":"s","duration":1,"background":"#000000","nodes":[
              {"id":"r","type":"shape","shape":"rect","width":40,"height":40,"x":100,"y":50,"fill":"#FFFFFF"}]}
            """)
        for (x, y) in [(100, 50), (81, 31), (119, 69), (10, 10)] {
            let p = pixel(grouped, x, y), q = pixel(plain, x, y)
            #expect(abs(p.r - q.r) <= 1 && abs(p.g - q.g) <= 1 && abs(p.b - q.b) <= 1, "\(x),\(y): \(p) vs \(q)")
        }
    }

    @Test func groupOpacityIsAppliedOnceWhenPrecomposed() throws {
        let precomp = try render(
            """
            {"id":"s","duration":1,"background":"#000000","nodes":[
              {"id":"g","type":"group","opacity":0.5,"adjust":{"contrast":1}},
              {"id":"r","type":"shape","parent":"g","shape":"rect","width":40,"height":40,"x":100,"y":50,"fill":"#FFFFFF"}]}
            """)
        let leaf = try render(
            """
            {"id":"s","duration":1,"background":"#000000","nodes":[
              {"id":"r","type":"shape","shape":"rect","width":40,"height":40,"x":100,"y":50,"fill":"#FFFFFF","opacity":0.5}]}
            """)
        let p = pixel(precomp, 100, 50), q = pixel(leaf, 100, 50)
        #expect(abs(p.g - 188) <= 2, "\(p)")
        #expect(abs(p.g - q.g) <= 3, "\(p) vs \(q)")
    }

    @Test func nestedGroupOpacitiesMultiplyDownTheHierarchy() throws {
        let img = try render(
            """
            {"id":"s","duration":1,"background":"#000000","nodes":[
              {"id":"g","type":"group","opacity":0.5,"adjust":{"contrast":1}},
              {"id":"h","type":"group","parent":"g","opacity":0.5,"adjust":{"contrast":1}},
              {"id":"r","type":"shape","parent":"h","shape":"rect","width":40,"height":40,"x":100,"y":50,"fill":"#FFFFFF"}]}
            """)
        let p = pixel(img, 100, 50)
        #expect(abs(p.g - 137) <= 2, "\(p)")
    }

    @Test func groupBlurSoftensTheWholeSubtree() throws {
        let soft = try render(
            """
            {"id":"s","duration":1,"background":"#000000","nodes":[
              {"id":"g","type":"group","effects":{"blur":8}},
              {"id":"r","type":"shape","parent":"g","shape":"rect","width":40,"height":40,"x":100,"y":50,"fill":"#FFFFFF"}]}
            """)
        let sharp = try render(
            """
            {"id":"s","duration":1,"background":"#000000","nodes":[
              {"id":"g","type":"group"},
              {"id":"r","type":"shape","parent":"g","shape":"rect","width":40,"height":40,"x":100,"y":50,"fill":"#FFFFFF"}]}
            """)
        #expect(pixel(soft, 100, 27).g > 10)
        #expect(pixel(sharp, 100, 27).g < 10)
        #expect(pixel(soft, 100, 50).g > 200)
    }

    @Test func groupMaskLimitsTheSubtree() throws {
        let img = try render(
            """
            {"id":"s","duration":1,"background":"#000000","nodes":[
              {"id":"m","type":"shape","shape":"rect","width":20,"height":20,"x":150,"y":50,"fill":"#FFFFFF"},
              {"id":"g","type":"group","mask":{"node":"m"}},
              {"id":"r","type":"shape","parent":"g","shape":"rect","width":200,"height":100,"x":100,"y":50,"fill":"#00FF00"}]}
            """)
        #expect(pixel(img, 150, 50).g > 200 && pixel(img, 150, 50).r < 10)
        #expect(pixel(img, 50, 50).g < 10)
    }

    @Test func groupBlendMatchesTheEquivalentLeafBlend() throws {
        let grouped = try render(
            """
            {"id":"s","duration":1,"background":"#FF8000","nodes":[
              {"id":"g","type":"group","blend":"multiply"},
              {"id":"r","type":"shape","parent":"g","shape":"rect","width":200,"height":100,"x":100,"y":50,"fill":"#808080"}]}
            """)
        let leaf = try render(
            """
            {"id":"s","duration":1,"background":"#FF8000","nodes":[
              {"id":"r","type":"shape","shape":"rect","width":200,"height":100,"x":100,"y":50,"fill":"#808080","blend":"multiply"}]}
            """)
        let p = pixel(grouped, 100, 50), q = pixel(leaf, 100, 50)
        #expect(abs(p.r - q.r) <= 3 && abs(p.g - q.g) <= 3 && abs(p.b - q.b) <= 3, "\(p) vs \(q)")
        #expect(p.r > 100 && p.b < 15, "\(p)")
    }

    @Test func textStaysReadableInAPrecomposedGroup() throws {
        let img = try render(
            """
            {"id":"s","duration":1,"background":"#000000","nodes":[
              {"id":"g","type":"group","opacity":0.5,"adjust":{"contrast":1}},
              {"id":"t","type":"text","parent":"g","text":"II","font":"Helvetica-Bold","size":60,"x":60,"y":20,"color":"#FFFFFF"}]}
            """)
        var lit = 0
        for y in 20..<80 {
            for x in 50..<150 where pixel(img, x, y).g > 60 { lit += 1 }
        }
        #expect(lit > 20, "glyphs should survive the group precomp at half opacity")
        #expect(pixel(img, 5, 5).g < 10)
    }

    // MARK: - 2D camera and parallax

    @Test func groupCameraZoomsAboutItsCenter() throws {
        let zoomed = try render(
            """
            {"id":"s","duration":1,"background":"#000000","nodes":[
              {"id":"cam","type":"group","camera":{"zoom":2,"center":[100,50]}},
              {"id":"r","type":"shape","parent":"cam","shape":"rect","width":20,"height":20,"x":125,"y":50,"fill":"#FFFFFF"}]}
            """)
        let plain = try render(
            """
            {"id":"s","duration":1,"background":"#000000","nodes":[
              {"id":"r","type":"shape","shape":"rect","width":20,"height":20,"x":125,"y":50,"fill":"#FFFFFF"}]}
            """)
        #expect(pixel(zoomed, 150, 50).g > 200)
        #expect(pixel(plain, 150, 50).g < 10)
    }

    @Test func parallaxPlanesFollowTheCameraByDepth() throws {
        let img = try render(
            """
            {"id":"s","duration":1,"background":"#000000","nodes":[
              {"id":"cam","type":"group","camera":{"x":40,"center":[100,50],"distance":1000}},
              {"id":"near","type":"shape","parent":"cam","shape":"rect","width":20,"height":20,"x":60,"y":40,"fill":"#FF0000","parallax":-500},
              {"id":"far","type":"shape","parent":"cam","shape":"rect","width":20,"height":20,"x":60,"y":60,"fill":"#0000FF","parallax":500}]}
            """)
        #expect(pixel(img, 140, 40).r > 200, "near plane should lead the pan")
        #expect(pixel(img, 87, 60).b > 200, "far plane should lag the pan")
        #expect(pixel(img, 140, 60).b < 10, "far plane must not reach the near plane's position")
    }

    // MARK: - Opt-in 2D motion blur

    @Test func overlayMotionBlurSmearsOnlyWhenOptedIn() throws {
        let nodes =
            ##"{"id":"r","type":"shape","shape":"rect","width":20,"height":20,"x":{"k":[[0,0],[0.2,200]]},"y":50,"fill":"#FFFFFF"}"##
        let on = try render(
            """
            {"id":"s","duration":1,"fps":30,"background":"#000000",
             "post":{"motionBlur":{"samples":5,"shutter":1,"overlay":true}},"nodes":[\(nodes)]}
            """, time: 0.1)
        let off = try render(
            """
            {"id":"s","duration":1,"fps":30,"background":"#000000",
             "post":{"motionBlur":{"samples":5,"shutter":1}},"nodes":[\(nodes)]}
            """, time: 0.1)
        #expect(pixel(on, 120, 50).g > 15, "opt-in should smear past the sharp edge")
        #expect(pixel(off, 120, 50).g < 10, "default keeps the 2D layer sharp")
        #expect(pixel(on, 100, 50).g > 150 && pixel(off, 100, 50).g > 200)
    }

    // MARK: - Keying, duotone, grain, boil

    @Test func inkKeyRemovesThePaperColour() throws {
        let img = try render(
            """
            {"id":"s","duration":1,"background":"#FF0000","nodes":[
              {"id":"r","type":"shape","shape":"rect","width":40,"height":40,"x":100,"y":50,"fill":"#FFFFFF",
               "key":{"mode":"ink","color":"#FFFFFF","tolerance":0.2,"softness":0.05}}]}
            """)
        let p = pixel(img, 100, 50)
        #expect(p.r > 200 && p.g < 15, "\(p)")
    }

    @Test func lumaKeyDropsTheDarkAreas() throws {
        let img = try render(
            """
            {"id":"s","duration":1,"background":"#FF0000","nodes":[
              {"id":"r","type":"shape","shape":"rect","width":40,"height":40,"x":100,"y":50,"fill":"#000000",
               "key":{"mode":"luma","tolerance":0.5,"softness":0.1}}]}
            """)
        let p = pixel(img, 100, 50)
        #expect(p.r > 200 && p.g < 15, "\(p)")
    }

    @Test func duotoneMapsBrightnessOntoTwoColours() throws {
        let img = try render(
            """
            {"id":"s","duration":1,"background":"#000000","nodes":[
              {"id":"r","type":"shape","shape":"rect","width":40,"height":40,"x":100,"y":50,"fill":"#808080",
               "duotone":{"shadows":"#0000FF","highlights":"#FF0000"}}]}
            """)
        let p = pixel(img, 100, 50)
        #expect(p.b > p.r + 40, "\(p)")
    }

    @Test func grainTexturesAFlatFill() throws {
        let img = try render(
            """
            {"id":"s","duration":1,"background":"#000000","nodes":[
              {"id":"r","type":"shape","shape":"rect","width":60,"height":60,"x":100,"y":50,"fill":"#808080",
               "grain":{"amount":0.5,"size":2,"rate":0}}]}
            """)
        var lo = 255, hi = 0
        for y in stride(from: 30, through: 70, by: 4) {
            for x in stride(from: 80, through: 120, by: 4) {
                let g = pixel(img, x, y).g
                lo = min(lo, g); hi = max(hi, g)
            }
        }
        #expect(hi - lo > 5, "grain should break up the flat fill (range \(hi - lo))")
    }

    @Test func boilKeepsThinStrokesContinuousAcrossPreviewScales() throws {
        let scene = try scene(
            """
            {"id":"s","duration":1,"background":"#000000","nodes":[
              {"id":"r","type":"shape","shape":"rect","width":820,"height":12,"x":480,"y":200,"fill":"#FFFFFF",
               "boil":{"amount":8,"rate":8}}]}
            """)
        let project = Project(name: "line", size: [960, 400])
        let renderer = try Renderer()
        for scale in [0.25, 0.6, 1.0] {
            func edge(_ time: Double) throws -> [Int] {
                let img = try renderer.image(scene: scene, project: project, assets: nil, time: time, scale: scale)
                return try (Int(110 * scale)..<Int(850 * scale)).map { x in
                    try #require((0..<img.height).first { pixel(img, x, $0).g >= 130 })
                }
            }
            let start = try edge(0)
            let held = try edge(0.04)
            let next = try edge(0.125)
            #expect(start == held)
            #expect(start != next)
            if scale == 1 {
                // The original edge is at 194. The default 4 px scissor would clip the peaks.
                #expect((start + next).min()! < 190)
            }
            for row in [start, next] {
                let jump = zip(row, row.dropFirst()).map { abs($0 - $1) }.max() ?? 0
                #expect(jump <= 2)
            }
        }
    }

    @Test func boilReRollsTheEdgesOverTime() throws {
        let json =
            """
            {"id":"s","duration":1,"background":"#000000","nodes":[
              {"id":"r","type":"shape","shape":"rect","width":40,"height":40,"x":100,"y":50,"fill":"#FFFFFF",
               "boil":{"amount":6,"rate":8}}]}
            """
        let a = try render(json, time: 0)
        let b = try render(json, time: 0.5)
        var changed = 0
        for x in 70...130 where abs(pixel(a, x, 30).g - pixel(b, x, 30).g) > 2 { changed += 1 }
        #expect(changed > 0, "boil should re-trace the edge between stepped frames")
    }

    // MARK: - Stepped animation

    @Test func stepHoldsPosesOnTwos() throws {
        let sc = try scene(
            """
            {"id":"s","duration":1,"nodes":[
              {"id":"r","type":"shape","shape":"rect","width":10,"height":10,"x":{"k":[[0,0],[1,300]]},"y":50,"step":2}]}
            """)
        let ev = Evaluator()
        ev.fps = 30
        func x(_ t: Double) throws -> Float {
            let n = try #require(ev.evaluate(sc, T: t).first)
            return n.world.columns.3.x
        }
        let a = try x(0), b = try x(0.03), c = try x(0.1)
        #expect(a == b, "same hold bucket should keep the pose")
        #expect(c > a + 1, "a later bucket should advance the pose")
    }

    @Test func schemaAcceptsTheNewMotionProperties() throws {
        let good = try scene(
            """
            {"id":"s","duration":1,"nodes":[
              {"id":"g","type":"group","camera":{"zoom":1.5,"x":10,"center":[0,0]},"blend":"screen"},
              {"id":"r","type":"shape","parent":"g","shape":"rect","width":10,"height":10,"x":0,"y":0,
               "parallax":200,"step":2,"key":{"mode":"ink"},"duotone":{"shadows":"#000","highlights":"#fff"},
               "grain":{"amount":0.2},"boil":{"amount":1}}]}
            """)
        #expect(Validator.validate(good).isEmpty, "\(Validator.validate(good))")
        let bad = try scene(
            """
            {"id":"s","duration":1,"nodes":[
              {"id":"r","type":"shape","shape":"rect","width":10,"height":10,"key":{"mode":"sepia"}}]}
            """)
        #expect(!Validator.validate(bad).isEmpty)
    }
}
