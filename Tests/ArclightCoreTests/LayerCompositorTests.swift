import Foundation
import Metal
import Testing

@testable import ArclightCore

@Suite(.requiresMetal) struct LayerCompositorTests {
    @Test func layersAndNestedGroupsHaveDistinctReusableTextures() throws {
        let renderer = try Renderer()
        func targets(_ depth: Int? = nil, width: Int = 32) throws -> FxKit.Targets {
            try renderer.fx.targets(device: renderer.device, width: width, height: 16, groupDepth: depth)
        }
        let layer = try targets()
        let group = try targets(0)
        let inner = try targets(1)
        #expect(group !== layer && inner !== group)
        #expect(try targets() === layer)
        #expect(try targets(0) === group)
        #expect(try targets(1) === inner)
        #expect(try targets(1, width: 64) !== inner)
        for width in 33...35 { _ = try targets(width: width) }
        #expect(try targets() !== layer)
        #expect(try targets(1) === inner)
    }

    @Test func missingAuxiliaryTexturesAreRetriedAndNeverAliasScratch() throws {
        let renderer = try Renderer()
        var available = 5
        let buffers = try FxKit.Targets(width: 32, height: 16) { format in
            guard available > 0 else { return nil }
            available -= 1
            let descriptor = MTLTextureDescriptor.texture2DDescriptor(
                pixelFormat: format, width: 32, height: 16, mipmapped: false)
            return renderer.device.makeTexture(descriptor: descriptor)
        }
        #expect(buffers.base == nil && buffers.maskTex == nil)
        #expect(buffers.jfaA == nil && buffers.jfaB == nil)
        available = 4
        let base = try #require(buffers.base)
        let mask = try #require(buffers.maskTex)
        let a = try #require(buffers.jfaA)
        let b = try #require(buffers.jfaB)
        #expect(base !== mask && mask !== buffers.tmp)
        #expect(a !== b && a.pixelFormat == FxKit.jfaFormat && b.pixelFormat == FxKit.jfaFormat)
        #expect(buffers.base === base && buffers.maskTex === mask)
    }

    @Test func blurThresholdsAndNestedEffectsAreIndependentOfPriorDraws() throws {
        let renderer = try Renderer()
        let project = Project(name: "fx", size: [221, 155])
        func draw(_ radius: Double) throws -> Data {
            let group = Node(
                id: "group", type: "group",
                props: ["opacity": .value(0.67), "effects": .value(["glow": ["radius": .number(radius)]])])
            let layer = Node(
                id: "r", type: "shape", parent: "group",
                props: [
                    "x": .value(171), "y": .value(10), "width": .value(32), "height": .value(44),
                    "fill": .value("#3FC0ED"), "effects": .value(["blur": .number(radius), "outline": ["width": 3]]),
                ])
            let s = Scene(id: "s", nodes: [group, layer])
            let image = try renderer.image(scene: s, project: project, assets: nil, time: 0)
            return try #require(ImageData.png(image))
        }
        let radii = [4.0, 15.9, 16, 47.9, 48, 72]
        let frames = try radii.map(draw)
        #expect(Set(frames).count >= 4)
        for (radius, expected) in zip(radii, frames).reversed() {
            #expect(try draw(radius) == expected)
        }
    }

    @Test func hugeEffectAndShutterSamplesStayBounded() throws {
        let renderer = try Renderer()
        let shape = Node(
            id: "r", type: "shape",
            props: [
                "x": .value(26), "y": .value(40), "height": .value(10), "width": .value(10),
                "effects": .value(["outline": ["width": .number(1e200)]]),
            ])
        var scene = Scene(id: "s", nodes: [shape])
        scene.post = .value(["motionBlur": ["samples": .number(1e200)]])
        let image = try renderer.image(
            scene: scene, project: Project(name: "p", size: [64, 80]), assets: nil, time: 0)
        #expect(image.width == 64 && image.height == 80)
    }
}
