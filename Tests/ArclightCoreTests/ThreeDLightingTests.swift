import CoreGraphics
import Foundation
import Testing
import simd

@testable import ArclightCore

@Suite struct ThreeDLightingTests {
    private let project = Project(name: "Lighting", size: [240, 160])

    private func node(_ id: String, _ type: String, _ props: [String: JSONValue]) -> Node {
        Node(id: id, type: type, props: props.mapValues(Prop.value))
    }

    private func scene(_ nodes: [Node]) -> Scene {
        var s = Scene(id: "lighting", duration: 2, nodes: nodes)
        s.background = .value("#000000")
        return s
    }

    private func pixel(_ img: CGImage, _ x: Int, _ y: Int) -> SIMD3<Double> {
        let data = CFDataGetBytePtr(img.dataProvider!.data!)!
        let i = y * img.bytesPerRow + x * 4
        return SIMD3(Double(data[i + 2]), Double(data[i + 1]), Double(data[i]))
    }

    private func luma(_ img: CGImage, _ x: Int, _ y: Int) -> Double {
        simd_dot(pixel(img, x, y), SIMD3(0.2126, 0.7152, 0.0722))
    }

    @Test func packsOnlyActiveEmittersAndCapsAtEight() {
        let group = node("group", "group", ["x": 10, "y": 20, "z": 30, "opacity": 0.5])
        var spot = node(
            "spot", "light",
            [
                "x": 2, "range": 80, "target": [12, 20, 110], "innerAngle": 10, "outerAngle": 40,
                "color": "#804000", "intensity": 2,
            ])
        spot.parent = group.id
        var future = node("future", "light", ["kind": "point", "x": -99])
        future.start = 1
        let disabled = node("off", "light", ["kind": "point", "intensity": 0])
        let invisible = node("invisible", "light", ["kind": "spot", "visible": false])
        let legacy = node("pool", "light", ["beam": ["height": 900]])
        let points = (0..<10).map { node("point-\($0)", "light", ["x": .number(Double($0)), "range": 70]) }
        let s = scene([group, legacy, future, disabled, invisible, spot] + points)
        let ev = Evaluator()
        let lights = Renderer.worldLights(
            ev.evaluate(s, T: 0), ambientSky: nil, ambientGround: nil, eye: SIMD3(1, 2, 3))
        #expect(lights.enabled)
        #expect(lights.eyeCount == SIMD4(1, 2, 3, 8))
        #expect(MemoryLayout<WorldLightU>.stride == 48)
        #expect(MemoryLayout<LightsU>.stride == 48 + 8 * 48)
        #expect(MemoryLayout<LightsU>.offset(of: \.lights) == 48)
        #expect(lights.lights.0.positionRange == SIMD4(12, 20, 30, 80))
        let color = RGBA.parse("#804000")!.linearPremultiplied()
        let radiance = lights.lights.0.colorInner
        #expect(SIMD3(radiance.x, radiance.y, radiance.z) == SIMD3(color.x, color.y, color.z))
        #expect(abs(radiance.w - cos(Float.pi / 18)) < 1e-6)
        let direction = lights.lights.0.directionOuter
        #expect(SIMD3(direction.x, direction.y, direction.z) == SIMD3(0, 0, 1))
        #expect(abs(direction.w - cos(Float.pi * 2 / 9)) < 1e-6)
        #expect(lights.lights.1.directionOuter.w == -1)
        #expect(lights.lights.7.positionRange.x == 6)
        let later = Renderer.worldLights(ev.evaluate(s, T: 1.5), ambientSky: nil, ambientGround: nil, eye: .zero)
        #expect(later.lights.0.positionRange.x == -99)
    }

    @Test func aimFallsBackToWorldRotationAndSceneTintsRoundTrip() throws {
        let lamp = node("spot", "light", ["kind": "spot", "rotationY": 90, "cone": ["height": 300]])
        let s = try SceneOps.apply(
            [["op": "scene", "ambientSky": "#6090FF", "ambientGround": "#FF8030"]], to: scene([lamp])
        ).scene
        let decoded = try JSONDecoder().decode(Scene.self, from: JSONEncoder().encode(s))
        #expect(decoded == s)
        #expect(Schema.check(lamp).isEmpty)
        #expect(Schema.checkScene(decoded).isEmpty)
        let ev = Evaluator()
        let light = try #require(ev.evaluate(decoded, T: 0).first)
        let direction = WorldLight(node: light).aim.direction
        #expect(simd_length(direction - SIMD3(1, 0, 0)) < 1e-6)
        let sky = try #require(RGBA.parse(ev.sceneValue(decoded.ambientSky, decoded, T: 0)))
        let ground = try #require(RGBA.parse(ev.sceneValue(decoded.ambientGround, decoded, T: 0)))
        let frame = Renderer.worldLights([], ambientSky: sky, ambientGround: ground, eye: .zero)
        #expect(frame.enabled && frame.eyeCount.w == 0)
        #expect(frame.sky.z > frame.sky.x && frame.ground.x > frame.ground.z)
        #expect(!Renderer.worldLights([], ambientSky: nil, ambientGround: nil, eye: .zero).enabled)
    }

    @Test(.requiresMetal) func pointAndSpotFallOffAcrossOneWallFace() throws {
        let wall = node(
            "wall", "box", ["x": 120, "y": 80, "z": 100, "size": [280, 160, 6], "shade": 0, "color": "#626262"])
        let settings: [String: JSONValue] = [
            "x": 55, "y": 80, "z": 55, "range": 135, "color": "#FFD5A0", "intensity": 2,
        ]
        let point = node("light", "light", settings)
        let spot = node(
            "light", "light",
            settings.merging(["target": [55, 80, 97], "innerAngle": 12, "outerAngle": 40]) { _, new in new })
        let renderer = try Renderer()
        func render(_ light: Node?) throws -> CGImage {
            var s = scene([wall] + (light.map { [$0] } ?? []))
            s.ambientSky = .value("#FFFFFF")
            s.ambientGround = .value("#FFFFFF")
            return try renderer.image(scene: s, project: project, assets: nil, time: 0)
        }
        let base = try render(nil)
        let omnidirectional = try render(point)
        let aimed = try render(spot)
        let baseline = luma(base, 75, 80)
        #expect(luma(omnidirectional, 75, 80) > baseline + 20)
        #expect(luma(omnidirectional, 103, 80) > baseline + 6)
        #expect(luma(omnidirectional, 75, 80) > luma(omnidirectional, 103, 80) + 8)
        #expect(abs(luma(omnidirectional, 178, 80) - baseline) < 1)
        #expect(abs(luma(aimed, 75, 80) - luma(omnidirectional, 75, 80)) < 2)
        #expect(luma(aimed, 94, 80) > baseline + 3)
        #expect(luma(aimed, 94, 80) < luma(omnidirectional, 94, 80) - 3)
        #expect(abs(luma(aimed, 108, 80) - baseline) < 1)
    }

    @Test(.requiresMetal) func modelReceivesLocalLight() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("lighting-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let obj = """
            v -1 -0.5 0
            v 1 -0.5 0
            v 1 0.5 0
            v -1 0.5 0
            f 1 2 3
            f 1 3 4
            """
        try obj.write(to: dir.appendingPathComponent("wall.obj"), atomically: true, encoding: .utf8)
        let model = node(
            "model", "model",
            ["src": "wall.obj", "x": 120, "y": 80, "z": 100, "size": 260, "shade": 0, "color": "#626262"])
        let point = node("point", "light", ["x": 55, "y": 80, "z": 55, "range": 135, "intensity": 2])
        var s = scene([model, point])
        s.ambientSky = .value("#FFFFFF")
        s.ambientGround = .value("#FFFFFF")
        let image = try Renderer().image(scene: s, project: project, assets: dir, time: 0)
        #expect(luma(image, 75, 80) > luma(image, 175, 80) + 20)
        #expect(abs(luma(image, 175, 80) - 98) < 2)
    }

    @Test(.requiresMetal) func ambientFollowsTheWorldNormal() throws {
        let top = node(
            "top", "box",
            ["x": 65, "y": 80, "size": [74, 125, 6], "rotationX": -45, "color": "#A0A0A0", "shade": 0])
        let bottom = node(
            "bottom", "box",
            ["x": 175, "y": 80, "size": [74, 125, 6], "rotationX": 45, "color": "#A0A0A0", "shade": 0])
        var s = scene([top, bottom])
        s.ambientSky = .value("#0033FF")
        s.ambientGround = .value("#FF3300")
        let image = try Renderer().image(scene: s, project: project, assets: nil, time: 0)
        let up = pixel(image, 65, 80), down = pixel(image, 175, 80)
        #expect(up.z > up.x + 40)
        #expect(down.x > down.z + 40)
    }

    @Test(.requiresMetal, arguments: ["beam", "cone"]) func shaftAimsAndDustDrifts(_ form: String) throws {
        let shaft = node(
            "shaft", "light",
            [
                "x": 45, "y": 115, "target": [198, 38, 0], "color": "#FFD599",
                form: form == "beam" ? ["width": 100, "intensity": 0.5] : ["radius": 55, "intensity": 0.9],
            ])
        let occluder = node(
            "occluder", "box", ["x": 120, "y": 80, "z": -25, "size": [30, 30, 8], "shade": 0, "color": "#000000"])
        let s = scene([shaft])
        let renderer = try Renderer()
        let first = try renderer.image(scene: s, project: project, assets: nil, time: 0)
        let next = try renderer.image(scene: s, project: project, assets: nil, time: 1)
        let blocked = try renderer.image(scene: scene([occluder, shaft]), project: project, assets: nil, time: 0)
        #expect(luma(first, 120, 77) > 55)
        #expect(luma(first, 45, 61) == 0)
        #expect(luma(first, 167, 54) > 25)
        #expect(luma(blocked, 120, 77) < 2)
        let changes = (80...157).map { x in
            let y = Int(115 - (Double(x - 45) * 77 / 153))
            return abs(luma(first, x, y) - luma(next, x, y))
        }
        #expect(changes.contains { $0 > 1 })
        #expect(changes.max()! < 20)
    }

    @Test(.requiresMetal) func coneHasVolumeWhenViewedAlongItsAxis() throws {
        let light = node(
            "cone", "light",
            ["x": 120, "y": 80, "target": [120, 80, 180], "cone": ["radius": 72, "intensity": 1.2]])
        let image = try Renderer().image(scene: scene([light]), project: project, assets: nil, time: 0)
        #expect(luma(image, 120, 80) > 80)
        #expect(luma(image, 141, 80) > 30)
        #expect(luma(image, 155, 80) > luma(image, 160, 80))
        #expect(luma(image, 170, 80) == 0)
    }

    @Test(.requiresMetal) func legacyBeamAndPoolStayStableAcrossFrames() throws {
        let legacy = node(
            "legacy", "light", ["x": 120, "y": 125, "beam": ["height": 90, "width": 44, "intensity": 0.5]])
        let renderer = try Renderer()
        let s = scene([legacy])
        let first = try renderer.image(scene: s, project: project, assets: nil, time: 0)
        let next = try renderer.image(scene: s, project: project, assets: nil, time: 1)
        #expect(luma(first, 120, 125) > 50)
        #expect(first.dataProvider!.data! as Data == next.dataProvider!.data! as Data)
    }
}
