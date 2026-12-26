import Foundation
import Testing
import simd

@testable import ArclightCore

@Suite struct InstanceBatchTests {
    private let camera = CameraState.make(nil, width: 240, height: 160)

    private func batch(
        _ fields: [String: JSONValue], type: String = "repeater", time: Double = 0
    ) -> InstanceBatch? {
        let node = EvalNode(
            node: Node(id: "r", type: type), world: M.translate(20, 12, 100) * M.scale(2, 3, 1),
            opacity: 1, t: time, props: fields)
        return InstanceBatch(node, camera: camera, evaluator: Evaluator(), time: time, duration: 1)
    }

    @Test func geometryUsesLocalBoundsAndWorldDepth() throws {
        let b = try #require(
            batch([
                "layout": "points", "points": [[-10, 0], [5, 4, 80], [1, 80], [20, -2000]], "ground": true,
            ]))
        #expect(b.footprint?.lower == SIMD2(-10, -2000))
        #expect(b.footprint?.size == SIMD2(30, 2080))
        #expect(b.footprint?.center == SIMD3(5, 0, -960))
        #expect(b.world[1] == SIMD3(30, 24, 180))
        #expect(b.depths[1] == camera.depth(b.world[1]))
        #expect(b.visibleOrder(near: camera.near) == [1, 2, 0])
        #expect(b.unitScale == 2)
        #expect(b.up == SIMD3(0, -3, 0))
        #expect(b.items == [["symbol": "basic/dot", "height": 40]])
    }

    @Test func aNewSampleReevaluatesPerInstanceMotionAndVisibility() throws {
        let fields: [String: JSONValue] = [
            "layout": "points", "points": [[0, 0], [0, 1], [0, 2]],
            "instance": ["x": ["expr": "t*10+i"], "opacity": ["expr": "i == 1 ? 0 : 1"]],
        ]
        let a = try #require(batch(fields))
        let b = try #require(batch(fields, time: 0.5))
        #expect(a.world[0] == SIMD3(20, 12, 100))
        #expect(b.world[0] == SIMD3(30, 12, 100))
        #expect(b.visibleOrder(near: camera.near) == [2, 0])
        #expect(b.footprint == nil)
    }

    @Test func emptyRepeatersAreSkippedAndLightsStillHaveOneEmitter() throws {
        #expect(batch(["layout": "points", "points": []]) == nil)
        #expect(batch([:], type: "shape") == nil)
        let b = try #require(batch([:], type: "light"))
        #expect(b.isLight && b.instances.count == 1 && b.instances.first?.lit == 1)
        #expect(b.world == [SIMD3(20, 12, 100)])
        #expect(b.items.isEmpty)
    }

    @Test func atlasHeightUsesAPaddedPowerOfTwoWithinTextureLimits() {
        #expect(SpriteAtlas.rasterHeight(for: 30) == 64)
        #expect(SpriteAtlas.rasterHeight(for: 60) == 128)
        #expect(SpriteAtlas.rasterHeight(for: 112) == 256)
        #expect(SpriteAtlas.rasterHeight(for: .greatestFiniteMagnitude) == 1024)
        #expect(SpriteAtlas.rasterHeight(for: .nan) == 64)
    }

    @Test(.requiresMetal) func missingGroundDimensionsAndEmptyAmbientCenterUseTheLayoutBounds() throws {
        let renderer = try Renderer()
        func render(_ ground: JSONValue, _ ambient: JSONValue) throws -> Data {
            let node = Node(
                id: "r", type: "repeater",
                props: [
                    "x": .value(120), "y": .value(120), "cols": .value(2), "rows": .value(2),
                    "ground": .value(ground), "ambient": .value(ambient),
                ])
            let scene = Scene(id: "s", nodes: [node])
            let image = try renderer.image(
                scene: scene, project: Project(name: "p", size: [240, 160]), assets: nil, time: 0)
            return try #require(ImageData.png(image))
        }
        #expect(try render(["size": []], ["center": []]) == render([:], [:]))
    }

    @Test func extremeDimensionsAndVariantsAvoidIntegerOverflow() throws {
        #expect(batch(["cols": .number(.greatestFiniteMagnitude)]) == nil)
        #expect(batch(["rows": 100000, "cols": 100000]) == nil)
        #expect(batch(["layout": "scatter", "count": .number(.infinity)]) == nil)
        #expect(batch(["layout": "ring", "count": .number(1e100)]) == nil)
        let fields: [String: JSONValue] = [
            "items": [["shape": "rect"], ["shape": "ellipse"]], "cols": 1, "rows": 1,
            "instance": ["variant": .number(.greatestFiniteMagnitude)],
        ]
        let b = try #require(batch(fields))
        #expect(b.instances.first?.variant == 1)
    }
}
