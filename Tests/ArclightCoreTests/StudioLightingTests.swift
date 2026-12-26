import CoreGraphics
import Foundation
import Testing
import simd

@testable import ArclightCore
@testable import ArclightMCP

@Suite struct StudioLightingTests {
    private let project = Project(name: "Studio", size: [240, 160])

    private func node(_ id: String, _ type: String, _ fields: [String: JSONValue]) -> Node {
        Node(id: id, type: type, props: fields.mapValues(Prop.value))
    }

    private func scene(_ nodes: [Node]) -> Scene {
        var s = Scene(id: "main", duration: 2, nodes: nodes)
        s.background = .value("#000000")
        s.ambientSky = .value("#101010")
        s.ambientGround = .value("#101010")
        return s
    }

    private func wall(finish: JSONValue = false) -> Node {
        node(
            "wall", "box",
            [
                "x": 120, "y": 80, "z": 105, "size": [380, 260, 10], "color": "#aaaaaa", "shade": 0,
                "finish": finish, "roughness": 0.18,
            ])
    }

    private func lamp(_ projector: JSONValue) -> Node {
        node(
            "key", "light",
            [
                "x": 20, "y": 80, "z": -100, "target": [210, 80, 100], "range": 540,
                "innerAngle": 26, "outerAngle": 36, "intensity": 4, "projector": projector,
            ])
    }

    private func red(_ img: CGImage, _ x: Int, _ y: Int = 80) -> Int {
        let data = img.dataProvider!.data!
        return Int(CFDataGetBytePtr(data)![y * img.bytesPerRow + x * 4 + 2])
    }

    @Test func guideValidationAndNestedAnimation() throws {
        for (type, field) in [("box", "finish"), ("model", "finish"), ("light", "projector"), ("text", "baseline")] {
            #expect(MCPServer.promptPreview(type)?.contains(field) == true)
        }
        let key = lamp(["haze": ["k": [[0, 0.2], [2, 0.6]]], "wind": [-7, 9, 15], "dust": 0.75])
        let receiver = wall(finish: ["metallic": 0.8, "brush": -0.7, "grain": ["k": [[0, 1], [2, 0]]]])
        #expect(Schema.check(key).isEmpty)
        #expect(Schema.check(receiver).isEmpty)
        #expect(Schema.check(lamp(["wind": [0, 1], "haze": -1, "scale": 0])).count == 3)
        #expect(!Schema.check(lamp(["dust": 1.1])).isEmpty)
        #expect(Schema.check(wall(finish: ["metallic": 2, "coat": -1, "brush": 1.1])).count == 3)
        #expect(!Schema.check(wall(finish: ["circular": 1])).isEmpty)
        #expect(!Schema.check(wall(finish: ["contact": -1])).isEmpty)
        let original = scene([key, receiver])
        let decoded = try JSONDecoder().decode(Scene.self, from: JSONEncoder().encode(original))
        #expect(original == decoded)
        let nodes = Evaluator().evaluate(decoded, T: 1)
        let haze = try #require(nodes[0].props["projector"]?["haze"]?.double)
        #expect(abs(haze - 0.4) < 1e-6)
        let light = Projector(source: WorldLight(node: nodes[0]), lightIndex: 0, slice: 0, side: 1024)
        #expect(light.dust == 0.75)
        let drift = light.uniform.driftScale
        #expect(SIMD3(drift.x, drift.y, drift.z) == SIMD3(-7, 9, 15))
        #expect(FinishU(nodes[1]).grain.x == 0.5)
        #expect(MemoryLayout<FinishU>.stride == 96)
        #expect(MemoryLayout<ProjectorU>.stride == 80)
    }

    @Test func projectorImpliesSpotAndConflictingKindIsDiagnosed() throws {
        var source = node("key", "light", ["projector": [:]])
        #expect(Schema.check(source).isEmpty)
        #expect(Schema.summary(source).hasPrefix("spot"))
        let light = WorldLight(node: try #require(Evaluator().evaluate(scene([source]), T: 0).first))
        #expect(light.emits && light.projected)
        #expect(try #require(light.uniform).directionOuter.w > 0)
        source.props["kind"] = .value("point")
        #expect(Schema.check(source).first?.contains("projector") == true)
        source.props["projector"] = .value(false)
        #expect(Schema.check(source).isEmpty)
    }

    @Test(.requiresMetal) func disabledSettingsAndInterleavedStudioFramesPreserveLegacyPixels() throws {
        let renderer = try Renderer()
        func pixels(_ nodes: [Node]) throws -> Data {
            try renderer.image(scene: scene(nodes), project: project, assets: nil, time: 0).dataProvider!.data! as Data
        }
        var plate = wall(), source = lamp(false)
        plate.props["finish"] = nil
        source.props["projector"] = nil
        let ordinary = try pixels([plate, source])
        let studio = try pixels([wall(finish: ["coat": 1]), lamp(["dust": 0.8, "haze": 0.3])])
        #expect(studio != ordinary)
        #expect(try pixels([wall(), lamp(false)]) == ordinary)
        #expect(try pixels([plate, source]) == ordinary)
    }

    @Test func activeIndicesAndAimedProjectionStayInSync() throws {
        let dark = node("off", "light", ["kind": "spot", "intensity": 0, "projector": [:]])
        let fill = node("fill", "light", ["kind": "point"])
        let overhead = node(
            "up", "light", ["target": [0, -25, 0], "rotation": 37, "projector": ["width": 48, "height": 12]])
        let s = scene([dark, fill, overhead, lamp([:])])
        var projections: [Projector] = []
        let u = Renderer.worldLights(Evaluator().evaluate(s, T: 1), ambientSky: nil, ambientGround: nil, eye: .zero) {
            i, source in
            projections.append(Projector(source: source, lightIndex: i, slice: projections.count, side: 1024))
        }
        #expect(u.eyeCount.w == 3)
        #expect(projections.map(\.lightIndex) == [1, 2])
        #expect(projections.map { $0.uniform.downSlice.w } == [1, 2])
        #expect(projections[0].uniform.aperture == SIMD4(24, 6, 1, 0))
        for p in projections {
            let cam = p.camera
            let center = cam.position + cam.forward * 25
            let clip = cam.viewProj * SIMD4(center, 1)
            #expect(abs(clip.x) + abs(clip.y) < 0.001)
            #expect(abs(clip.z / clip.w - (p.uniform.depth.x - p.uniform.depth.y / 25)) < 0.0001)
        }
    }

    @Test(.requiresMetal) func movingSilhouetteChangesOnlyTheLightItBlocks() throws {
        let renderer = try Renderer()
        var card = node("card", "shape", ["3d": true, "y": 80, "width": 32, "height": 42])
        card.props["x"] = .keys([Keyframe(t: 0, v: 115), Keyframe(t: 1, v: 78)])
        let fill = node(
            "fill", "light", ["kind": "point", "x": 200, "y": 80, "z": 20, "range": 200, "color": "#0000FF"])
        func frame(_ setting: JSONValue, _ t: Double) throws -> CGImage {
            try renderer.image(
                scene: scene([wall(), card, fill, lamp(setting)]), project: project, assets: nil, time: t)
        }
        let before = try frame(false, 0)
        let first = try frame(["width": 0], 0)
        let moved = try frame(["width": 0], 1)
        let replay = try frame(["width": 0], 0)
        #expect(first.dataProvider!.data! == replay.dataProvider!.data!)
        #expect(red(before, 182) > red(first, 182) + 60)
        #expect(red(moved, 182) == red(before, 182))
        #expect(red(moved, 131) + 60 < red(first, 131))
        let bytes = first.dataProvider!.data!
        #expect(Int(CFDataGetBytePtr(bytes)![80 * first.bytesPerRow + 4 * 182]) > 50)
        let soft = try frame(["width": 42], 0)
        func halfShaded(_ im: CGImage) -> Int {
            (145...219).filter { x in red(im, x) > 22 && red(im, x) + 10 < red(before, x) }.count
        }
        #expect(halfShaded(soft) >= halfShaded(first) + 9)
    }

    @Test(.requiresMetal) func twoProjectorsKeepIndependentVisibilityAcrossDraftAndReordering() throws {
        let renderer = try Renderer()
        let card = node("gobo", "shape", ["3d": true, "x": 115, "y": 80, "width": 32, "height": 42])
        var left = lamp(["width": 0])
        left.props["target"] = .value([120, 80, 100])
        left.props["color"] = .value("#FF0000")
        let right = node(
            "right", "light",
            [
                "x": 220, "y": 80, "z": -100, "target": [120, 80, 100], "range": 540,
                "innerAngle": 26, "outerAngle": 36, "intensity": 4, "color": "#0000FF", "projector": ["width": 0],
            ])
        func frame(_ lights: [Node], draft: Bool) throws -> CGImage {
            renderer.draft = draft
            return try renderer.image(scene: scene([wall(), card] + lights), project: project, assets: nil, time: 0)
        }
        func blue(_ img: CGImage, _ x: Int) -> Int {
            Int(CFDataGetBytePtr(img.dataProvider!.data!)![80 * img.bytesPerRow + x * 4])
        }
        let both = try frame([left, right], draft: false)
        let reversed = try frame([right, left], draft: true)
        for im in [both, reversed] {
            #expect(red(im, 182) + 60 < blue(im, 182))
            #expect(blue(im, 48) + 60 < red(im, 48))
        }
        _ = try frame([right], draft: false)
        #expect(try frame([left, right], draft: false).dataProvider!.data! == both.dataProvider!.data!)
    }

    @Test(.requiresMetal) func contactShadingRequiresANearbySurfaceAndStaysOnTheReceiver() throws {
        let renderer = try Renderer()
        func frame(radius: Double, z: Double) throws -> CGImage {
            let lip = node(
                "lip", "shape",
                ["3d": true, "x": 120, "y": 80, "z": .number(z), "width": 70, "height": 90, "fill": "#ff0000"])
            var shot = scene([wall(finish: ["contact": .number(radius)]), lip])
            shot.ambientSky = .value("#aaaaaa")
            shot.ambientGround = .value("#aaaaaa")
            return try renderer.image(scene: shot, project: project, assets: nil, time: 0)
        }
        let base = try frame(radius: 0, z: 80)
        let close = try frame(radius: 60, z: 80)
        func blue(_ img: CGImage) -> Int {
            Int(CFDataGetBytePtr(img.dataProvider!.data!)![80 * img.bytesPerRow + 149 * 4])
        }
        // A red overhang shields the blue channel while returning some red to the wall.
        #expect(blue(close) + 10 < blue(base))
        #expect(red(close, 149) > blue(close) + 5)
        #expect(red(close, 120) == red(base, 120))
        #expect(red(close, 220) == red(base, 220))
        #expect(try frame(radius: 60, z: 0).dataProvider!.data! == frame(radius: 0, z: 0).dataProvider!.data!)
        #expect(try frame(radius: 60, z: 80).dataProvider!.data! == close.dataProvider!.data!)
    }

    @Test(.requiresMetal) func distantTiltedPlaneDoesNotOccludeItself() throws {
        let renderer = try Renderer()
        func frame(radius: Double) throws -> CGImage {
            let plane = node(
                "plane", "box",
                [
                    "size": [3200, 3000, 10], "color": "#aaaaaa", "shade": 0, "rotationX": 23, "rotationY": -9,
                    "finish": ["contact": .number(radius)],
                ])
            var shot = scene([plane])
            shot.camera = .value(["position": [0, 0, -5900], "target": [0, 0, 0], "fov": 4])
            shot.ambientSky = .value("#dddddd")
            shot.ambientGround = .value("#dddddd")
            return try renderer.image(scene: shot, project: project, assets: nil, time: 0)
        }
        let clean = try frame(radius: 0)
        #expect(red(clean, 120) > 100)
        #expect(try frame(radius: 190).dataProvider!.data! == clean.dataProvider!.data!)
    }

    @Test(.requiresMetal) func studioPassesComposeAcrossShutterSamplesAndRandomSeeks() throws {
        let renderer = try Renderer()
        let card = node(
            "ink", "text",
            [
                "3d": true, "x": 120, "y": 80, "z": 78, "size": 58, "text": "ARCH", "align": "center",
                "valign": "middle", "color": "#681000",
                "baseline": [
                    "from": [-100, 20], "c1": [-40, -32], "c2": [40, -32], "to": [100, 20],
                    "offset": ["k": [[0, -20], [2, 20]]],
                ],
            ])
        let plate = wall(finish: ["grain": 0.4, "brush": 0.6, "contact": 60])
        let source = lamp(["haze": 0.3, "dust": 0.5, "width": 20, "height": 44])
        var shot = scene([plate, card, source])
        shot.camera = .value(["dof": ["focus": 305, "blur": 5, "range": 0.2]])
        shot.post = .value(["motionBlur": ["samples": 3, "shutter": 0.6], "bloom": ["intensity": 0.15]])
        func pixels(_ t: Double, _ scale: Double = 1) throws -> Data {
            try renderer.image(scene: shot, project: project, assets: nil, time: t, scale: scale)
                .dataProvider!.data! as Data
        }
        let first = try pixels(1.25)
        #expect(try pixels(0.1) != first)
        renderer.draft = true
        _ = try pixels(0.3, 0.5)
        renderer.draft = false
        #expect(try pixels(1.25) == first)
        shot.nodes[0].props["finish"] = .value(["grain": 0.4, "brush": 0.6])
        #expect(try pixels(1.25) != first)
    }

    @Test(.requiresMetal) func fullMetalReflectsAmbientEvenAtMaximumLocalShade() throws {
        let renderer = try Renderer()
        var plate = wall(finish: ["metallic": 1])
        plate.props["shade"] = .value(1)
        var shot = scene([plate])
        shot.ambientSky = .value("#c0c0c0")
        shot.ambientGround = .value("#c0c0c0")
        let bright = try renderer.image(scene: shot, project: project, assets: nil, time: 0)
        shot.ambientSky = .value("#000000")
        shot.ambientGround = .value("#000000")
        let dark = try renderer.image(scene: shot, project: project, assets: nil, time: 0)
        #expect(red(bright, 120) > red(dark, 120) + 90)
    }

    @Test(.requiresMetal) func holesAndBlendedCardsRemainOpenToLight() throws {
        var ring = node(
            "ring", "shape",
            [
                "3d": true, "shape": "ellipse", "x": 115, "y": 80, "width": 36, "height": 36,
                "stroke": "#FFFFFF", "strokeWidth": 8,
            ])
        let renderer = try Renderer()
        func frame() throws -> CGImage {
            try renderer.image(
                scene: scene([wall(), ring, lamp(["width": 0])]), project: project, assets: nil, time: 0)
        }
        let cutout = try frame()
        #expect(red(cutout, 182) > red(cutout, 182, 105) + 60)
        ring.props["blend"] = .value("screen")
        #expect(try red(frame(), 182, 105) > red(cutout, 182, 105) + 60)
        ring.props["blend"] = nil
        ring.props["opacity"] = .value(0.3)
        #expect(try red(frame(), 182, 105) > red(cutout, 182, 105) + 60)
    }

    @Test(.requiresMetal) func animatedModelCastsItsCurrentPose() throws {
        let directory = try TempProject("projection")
        defer { directory.remove() }
        try GLTFBuilder.slidingCube().write(to: directory.url.appendingPathComponent("slide.glb"))
        let cube = node(
            "cube", "model",
            ["x": 86, "y": 80, "src": "slide.glb", "size": 30, "clipLoop": false, "finish": ["coat": 0.4]])
        let renderer = try Renderer()
        let shot = scene([wall(), cube, lamp(["width": 4])])
        let a = try renderer.image(scene: shot, project: project, assets: directory.url, time: 0)
        let b = try renderer.image(scene: shot, project: project, assets: directory.url, time: 1)
        #expect(red(a, 132) + 55 < red(b, 132))
        #expect(red(a, 194) > red(b, 194) + 55)
    }

    @Test(.requiresMetal) func hazeStopsAtTheCameraDepthAndInLightSpace() throws {
        let renderer = try Renderer()
        let source = node(
            "source", "light",
            [
                "y": 80, "target": [180, 80, 0], "range": 290, "innerAngle": 12, "outerAngle": 20, "intensity": 6,
                "projector": ["haze": 0.6, "turbulence": 1, "scale": 32, "wind": [16, 0, 0]],
            ])
        let gobo = node("gobo", "box", ["x": 75, "y": 80, "size": [4, 70, 70], "color": "#000000"])
        let flag = node(
            "flag", "shape", ["3d": true, "x": 150, "y": 80, "z": -100, "width": 10, "height": 40, "fill": "#000000"])
        func frame(_ extras: [Node], _ t: Double = 0) throws -> CGImage {
            try renderer.image(scene: scene([source] + extras), project: project, assets: nil, time: t)
        }
        let open = try frame([])
        #expect(red(open, 175) > 40)
        #expect(try red(frame([gobo]), 175) < 3)
        #expect(try red(frame([flag]), 175) < 3)
        #expect(try frame([], 1).dataProvider!.data! != open.dataProvider!.data!)
        #expect(try frame([]).dataProvider!.data! == open.dataProvider!.data!)
    }

    @Test(.requiresMetal) func aBroadSourceSoftensThinShadowsInAirButDoesNotLeakThroughAWall() throws {
        let renderer = try Renderer()
        func center(aperture: Double, height: Double) throws -> Int {
            let source = node(
                "source", "light",
                [
                    "y": 80, "target": [180, 80, 0], "range": 290, "innerAngle": 12, "outerAngle": 20, "intensity": 6,
                    "projector": ["width": 0, "height": .number(aperture), "haze": 0.6, "turbulence": 0],
                ])
            let spoke = node(
                "spoke", "box", ["x": 75, "y": 80, "size": [4, .number(height), 120], "color": "#000000"])
            let image = try renderer.image(scene: scene([source, spoke]), project: project, assets: nil, time: 0)
            return red(image, 175)
        }
        let hard = try center(aperture: 0, height: 6)
        #expect(hard < 4)
        #expect(try center(aperture: 34, height: 6) > hard + 30)
        #expect(try center(aperture: 34, height: 70) < 4)
    }

    @Test(.requiresMetal) func dustMovesWithWindIsOccludedAndReplaysOnSeek() throws {
        let renderer = try Renderer()
        let source = node(
            "source", "light",
            [
                "y": 80, "target": [180, 80, 0], "range": 290, "innerAngle": 18, "outerAngle": 23, "intensity": 8,
                "projector": ["dust": 1, "wind": [-12, 0, 0]],
            ])
        let flag = node(
            "flag", "shape", ["3d": true, "x": 120, "y": 80, "z": -130, "width": 400, "height": 300, "fill": "#000000"])
        func pixels(_ nodes: [Node], _ t: Double) throws -> Data {
            try renderer.image(scene: scene(nodes), project: project, assets: nil, time: t).dataProvider!.data! as Data
        }
        let dark = try pixels([flag], 0)
        let first = try pixels([source], 0)
        #expect(first != dark)
        #expect(try pixels([source], 1) != first)
        #expect(try pixels([source, flag], 0) == dark)
        #expect(try pixels([source], 0) == first)
    }

    @Test(.requiresMetal) func circularGrainFollowsRadiusAroundTheLocalAxis() throws {
        let renderer = try Renderer()
        func frame(circular: Bool, rotation: Double) throws -> CGImage {
            var disc = wall(finish: [
                "metallic": 0.9, "brush": 0.85, "circular": .bool(circular), "grain": 0.8, "scale": 6,
            ])
            disc.props["rotation"] = .value(.number(rotation))
            return try renderer.image(
                scene: scene([disc, lamp(["width": 25, "height": 115])]), project: project, assets: nil, time: 0)
        }
        let a = try frame(circular: true, rotation: 0)
        let b = try frame(circular: true, rotation: 90)
        let linear = try frame(circular: false, rotation: 0)
        func error(_ image: CGImage) -> Int {
            var sum = 0
            for y in stride(from: 20, to: 140, by: 4) {
                for x in stride(from: 68, to: 173, by: 4) {
                    sum += abs(red(a, x, y) - red(image, x, y))
                }
            }
            return sum
        }
        #expect(error(linear) > 500)
        #expect(error(b) < error(linear) / 10)
    }

    @Test func pixelRaysFollowLensRollAndOutputScale() {
        let camera = CameraState.make(["roll": 37, "fov": 61], width: 240, height: 160)
        let rays = PixelRays(camera, scale: 2)
        let step = 1 / (2 * camera.focalPx)
        #expect(abs(simd_dot(rays.right, camera.right) - step) < 1e-7)
        #expect(abs(simd_dot(rays.down, camera.up) + step) < 1e-7)
        #expect(abs(simd_dot(rays.right, rays.down)) < 1e-7)
        #expect(abs(simd_dot(rays.down, camera.forward)) < 1e-7)
    }

    @Test(.requiresMetal) func subpixelGrainIsFilteredUntilTheCameraCanResolveIt() throws {
        let renderer = try Renderer()
        func frame(_ grain: Double, scale: Double) throws -> Data {
            let plate = wall(finish: ["metallic": 0.5, "grain": .number(grain), "scale": 0.9])
            return try renderer.image(
                scene: scene([plate, lamp(["width": 65])]), project: project, assets: nil, time: 0, scale: scale
            ).dataProvider!.data! as Data
        }
        let small = try frame(1, scale: 1)
        #expect(try frame(0, scale: 1) == small)
        let large = try frame(1, scale: 2)
        #expect(try frame(0, scale: 2) != large)
        #expect(try frame(1, scale: 1) == small)
        #expect(try frame(1, scale: 2) == large)
    }

    @Test(.requiresMetal) func polishedMetalReflectsTheOrientedPanelAndKeepsItsTexture() throws {
        let renderer = try Renderer()
        func frame(_ rotation: Double, grain: Double = 0, time: Double = 0) throws -> CGImage {
            let source = node(
                "panel", "light",
                [
                    "x": 120, "y": 80, "z": -100, "rotation": .number(rotation), "intensity": 0.3, "range": 360,
                    "projector": ["width": 21, "height": 150],
                ])
            let plate = wall(finish: ["metallic": 0.9, "grain": .number(grain), "scale": 8])
            return try renderer.image(scene: scene([plate, source]), project: project, assets: nil, time: time)
        }
        let vertical = try frame(0)
        let horizontal = try frame(90)
        #expect(red(vertical, 120, 58) > red(vertical, 142) + 40)
        #expect(red(horizontal, 142) > red(horizontal, 120, 58) + 40)
        let textured = try frame(0, grain: 0.92)
        #expect(textured.dataProvider!.data! != vertical.dataProvider!.data!)
        #expect(try frame(0, grain: 0.92, time: 1).dataProvider!.data! == textured.dataProvider!.data!)
    }
}
