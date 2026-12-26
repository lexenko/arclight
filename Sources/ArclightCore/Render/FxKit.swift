import Foundation
import Metal
import simd

final class FxKit {
    static let jfaFormat: MTLPixelFormat = .rgba32Float

    let adjust, blur, tint, mask, blend, over, jfaInit, jfaStep, outline, resample: MTLRenderPipelineState
    let boil, key, duotone, grain: MTLRenderPipelineState
    private var small: [SIMD2<Int>: (MTLTexture, MTLTexture)] = [:]

    init(
        plain: (String) throws -> MTLRenderPipelineState, over: (String) throws -> MTLRenderPipelineState,
        jfa: (String) throws -> MTLRenderPipelineState
    ) throws {
        adjust = try plain("fx_adjust_fs")
        blur = try plain("fx_blur_fs")
        tint = try plain("fx_tint_fs")
        mask = try plain("fx_mask_fs")
        blend = try plain("fx_blend_fs")
        resample = try plain("fx_resample_fs")
        boil = try plain("fx_boil_fs")
        key = try plain("fx_key_fs")
        duotone = try plain("fx_duotone_fs")
        grain = try plain("fx_grain_fs")
        self.over = try over("fx_layer_fs")
        outline = try over("fx_outline_fs")
        jfaInit = try jfa("fx_jfa_init_fs")
        jfaStep = try jfa("fx_jfa_step_fs")
    }

    private static func texture(
        _ device: MTLDevice, _ format: MTLPixelFormat, width: Int, height: Int
    ) -> MTLTexture? {
        let d = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: format, width: max(width, 1), height: max(height, 1), mipmapped: false)
        d.usage = [.renderTarget, .shaderRead]
        d.storageMode = .private
        return device.makeTexture(descriptor: d)
    }

    func smallPair(device: MTLDevice, width w: Int, height h: Int) -> (MTLTexture, MTLTexture)? {
        let key = SIMD2(w, h)
        if let pair = small[key] { return pair }
        guard let a = Self.texture(device, Renderer.hdrFormat, width: w, height: h),
            let b = Self.texture(device, Renderer.hdrFormat, width: w, height: h)
        else { return nil }
        if small.count >= 4 { small.removeAll() }
        small[key] = (a, b)
        return (a, b)
    }

    final class Targets {
        let width, height: Int
        let layer, a, b, comp, tmp: MTLTexture
        private let make: (MTLPixelFormat) -> MTLTexture?
        private var _base, _mask, _jfaA, _jfaB: MTLTexture?

        init(width: Int, height: Int, make: @escaping (MTLPixelFormat) -> MTLTexture?) throws {
            self.width = width; self.height = height; self.make = make
            let f = Renderer.hdrFormat
            guard let l = make(f), let a = make(f), let b = make(f), let c = make(f), let t = make(f) else {
                throw RenderError.setup("effect textures")
            }
            layer = l; self.a = a; self.b = b; comp = c; tmp = t
        }

        // An allocation failure must never turn an input into its own output or
        // substitute an HDR texture for a jump-flood texture of a different format.
        private func lazy(_ slot: inout MTLTexture?, _ f: MTLPixelFormat) -> MTLTexture? {
            if let t = slot { return t }
            let t = make(f)
            slot = t
            return t
        }
        var base: MTLTexture? { lazy(&_base, Renderer.hdrFormat) }
        var maskTex: MTLTexture? { lazy(&_mask, Renderer.hdrFormat) }
        var jfaA: MTLTexture? { lazy(&_jfaA, FxKit.jfaFormat) }
        var jfaB: MTLTexture? { lazy(&_jfaB, FxKit.jfaFormat) }
    }

    // Groups at the same depth draw sequentially. Each nested depth needs its own
    // surfaces so an inner group cannot overwrite a partially drawn outer group.
    private struct TargetPool {
        let capacity: Int
        var entries: [(depth: Int, targets: Targets)] = []

        mutating func targets(device: MTLDevice, width: Int, height: Int, depth: Int = 0) throws -> Targets {
            if let match = entries.first(where: {
                $0.depth == depth && $0.targets.width == width && $0.targets.height == height
            }) {
                return match.targets
            }
            let result = try Targets(width: width, height: height) { format in
                FxKit.texture(device, format, width: width, height: height)
            }
            if entries.count >= capacity { entries.removeFirst() }
            entries.append((depth, result))
            return result
        }
    }

    private var layers = TargetPool(capacity: 3)
    private var groups = TargetPool(capacity: 6)

    func targets(device: MTLDevice, width: Int, height: Int, groupDepth: Int? = nil) throws -> Targets {
        if let groupDepth {
            return try groups.targets(device: device, width: width, height: height, depth: groupDepth)
        }
        return try layers.targets(device: device, width: width, height: height)
    }
}
