import Foundation
import Testing
import simd

@testable import ArclightCore

struct TransformedBoundsTests {
    @Test func boundsEncloseExactlyTheFourTransformedCorners() {
        let box = CGRect(x: -23.75, y: -1.5, width: 108.125, height: 19.125)
        for degrees in stride(from: -180, through: 180, by: 15) {
            for scale: Float in [-1.25, 0, 0.75, 2] {
                let world = M.translate(152, 233, 0) * M.rotateZ(Float(degrees) * .pi / 180) * M.scale(scale, -2.5, 1)
                let result = M.transformRect(box, matrix: world)
                var points: [SIMD4<Float>] = []
                for x in [box.minX, box.maxX] {
                    for y in [box.minY, box.maxY] {
                        points.append(world * SIMD4(Float(x), Float(y), 0, 1))
                    }
                }
                #expect(points.map(\.x).min() == Float(result.minX))
                #expect(points.map(\.x).max() == Float(result.maxX))
                #expect(points.map(\.y).min() == Float(result.minY))
                #expect(points.map(\.y).max() == Float(result.maxY))
            }
        }
    }

    @Test(.requiresMetal) func effectsClampExtremeOffscreenCoordinatesBeforeConvertingToPixels() throws {
        let renderer = try Renderer()
        let node = Node(
            id: "layer", type: "shape",
            props: [
                "width": .value(50), "height": .value(20), "effects": .value(["blur": 2]),
            ])
        let scene = Scene(id: "s", duration: 1, nodes: [node])
        var evaluated = try #require(renderer.evaluator.evaluate(scene, T: 0).first)
        for point: Float in [-1e30, 1e30] {
            for translation in [M.translate(point, 0, 0), M.translate(0, point, 0)] {
                evaluated.world = translation
                let clip = renderer.effectRegion(evaluated, scale: 2, width: 320, height: 200)
                #expect(clip.x == 0 && clip.y == 0)
                #expect(clip.width == 1 && clip.height == 1)
            }
        }
    }
}
