import Metal
import Testing

@testable import ArclightCore

struct RenderSetupTests {
    private func attachment(
        _ mode: RenderSetup.Blend, focus: Bool = false
    ) -> MTLRenderPipelineColorAttachmentDescriptor {
        let descriptor = MTLRenderPipelineColorAttachmentDescriptor()
        RenderSetup.configure(descriptor, blend: mode, isCoc: focus)
        return descriptor
    }

    @Test func cardsBlendColorOverCoverageWithoutAffectingFocus() {
        for mode in CardBlend.allCases {
            let color = attachment(.card(mode))
            #expect(color.isBlendingEnabled)
            #expect(color.sourceAlphaBlendFactor == .one)
            #expect(color.destinationAlphaBlendFactor == .oneMinusSourceAlpha)
            #expect(attachment(.card(mode), focus: true).writeMask.isEmpty)
        }
        #expect(attachment(.card(.add)).destinationRGBBlendFactor == .one)
        #expect(attachment(.card(.screen)).destinationRGBBlendFactor == .oneMinusSourceColor)
        #expect(attachment(.card(.multiply)).sourceRGBBlendFactor == .destinationColor)
        #expect(attachment(.card(.multiply)).destinationRGBBlendFactor == .oneMinusSourceAlpha)
    }

    @Test func focusWritesAndModulationAreIndependentOfColorBlending() {
        for mode in [RenderSetup.Blend.modulate, .additive, .premulNoCoc] {
            #expect(attachment(mode).isBlendingEnabled)
            #expect(attachment(mode, focus: true).writeMask.isEmpty)
        }
        #expect(attachment(.depthOnly).writeMask.isEmpty)
        #expect(attachment(.depthOnly, focus: true).writeMask.isEmpty)
        #expect(attachment(.additiveAll, focus: true).writeMask == .all)
        #expect(attachment(.additiveAll, focus: true).destinationAlphaBlendFactor == .one)
        #expect(attachment(.premul, focus: true).destinationRGBBlendFactor == .oneMinusSourceAlpha)
        #expect(attachment(.modulate).sourceAlphaBlendFactor == .zero)
        #expect(attachment(.modulate).destinationAlphaBlendFactor == .one)
        #expect(attachment(.scatter).destinationRGBBlendFactor == .one)
        #expect(attachment(.scatter).destinationAlphaBlendFactor == .oneMinusSourceAlpha)
    }

    @Test func pixelRoundingPreservesTheImageAndPreviewConventions() {
        #expect(Renderer.pixelSize(width: 7, height: 1, scale: 0.5).width == 4)
        #expect(Renderer.pixelSize(width: 7, height: 1, scale: 0.5, rounding: .towardZero).width == 3)
        #expect(Renderer.pixelSize(width: 7, height: 1, scale: 0.1).height == 1)
        #expect(Renderer.pixelSize(width: 1, height: 1, scale: .nan).height == 1)
        #expect(Renderer.pixelSize(width: 7, height: 1, scale: .greatestFiniteMagnitude).width == Int.max)
    }

    @Test(.requiresMetal) func texturesPreserveFallbackPixelsAndClampSmallBloomLevels() throws {
        let renderer = try Renderer()
        for (texture, byte) in [(renderer.whiteTexture, UInt8.max), (renderer.zeroTexture, 0)] {
            var pixel = SIMD4<UInt8>.zero
            texture.getBytes(&pixel, bytesPerRow: 4, from: MTLRegionMake2D(0, 0, 1, 1), mipmapLevel: 0)
            #expect(pixel == SIMD4(repeating: byte))
        }
        let targets = try renderer.makeTargets(width: 33, height: 1)
        #expect(targets.bloom.map { $0.width } == [16, 8, 4, 2, 1, 1])
        #expect(targets.bloom.allSatisfy { $0.height == 1 && $0.storageMode == .private })
        #expect(targets.depth.pixelFormat == Renderer.depthFormat)
        #expect(throws: RenderError.self) { try renderer.makeTargets(width: 0, height: 1) }
        #expect(throws: RenderError.self) { try renderer.makeTargets(width: 1, height: SafeNumber.maxCanvas + 1) }
        for scale in [Double.nan, .infinity, .greatestFiniteMagnitude] {
            #expect(throws: RenderError.self) {
                try renderer.image(
                    scene: Scene(id: "test"), project: Project(name: "test"), assets: nil, time: 0, scale: scale)
            }
        }
    }
}
