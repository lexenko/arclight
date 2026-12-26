import Foundation
import Metal

extension RenderTargets {
    static func texture(
        _ device: MTLDevice, _ format: MTLPixelFormat, width: Int, height: Int, storage: MTLStorageMode = .private
    ) -> MTLTexture? {
        guard width <= SafeNumber.maxCanvas, height <= SafeNumber.maxCanvas else { return nil }
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: format, width: max(width, 1), height: max(height, 1), mipmapped: false)
        descriptor.usage = [.renderTarget, .shaderRead]
        descriptor.storageMode = storage
        return device.makeTexture(descriptor: descriptor)
    }
}

extension Renderer {
    public static func pixelSize(width: Int, height: Int, scale: Double) -> (width: Int, height: Int) {
        pixelSize(width: width, height: height, scale: scale, rounding: .toNearestOrAwayFromZero)
    }

    /// Stills round to the nearest pixel. Preview and benchmark buffers truncate.
    static func pixelSize(
        width: Int, height: Int, scale: Double, rounding: FloatingPointRoundingRule
    ) -> (width: Int, height: Int) {
        func dimension(_ n: Int) -> Int {
            let value = (Double(n) * scale).rounded(rounding)
            guard value > 1 else { return 1 }
            // Preserve large requested sizes for callers that display them. Allocation
            // rejects unsupported textures before any pixel-count multiplication.
            return Int(exactly: value) ?? Int.max
        }
        return (dimension(width), dimension(height))
    }

    public func makeTargets(width w: Int, height h: Int) throws -> RenderTargets {
        guard (1...SafeNumber.maxCanvas).contains(w), (1...SafeNumber.maxCanvas).contains(h) else {
            throw RenderError.setup("invalid texture dimensions \(w)×\(h)")
        }
        func tex(_ fmt: MTLPixelFormat, _ w: Int, _ h: Int) throws -> MTLTexture {
            guard let t = RenderTargets.texture(device, fmt, width: w, height: h) else {
                throw RenderError.setup(fmt == Renderer.depthFormat ? "depth texture" : "textures")
            }
            return t
        }
        let depth = try tex(Renderer.depthFormat, w, h)
        var bloom: [MTLTexture] = []
        for i in 1...6 { bloom.append(try tex(Renderer.hdrFormat, w >> i, h >> i)) }
        return RenderTargets(
            width: w, height: h, hdrA: try tex(Renderer.hdrFormat, w, h), hdrB: try tex(Renderer.hdrFormat, w, h),
            coc: try tex(Renderer.cocFormat, w, h), bloom: bloom, accum: try tex(Renderer.hdrFormat, w, h),
            cover: try tex(Renderer.coverFormat, w, h), depth: depth,
            ovAccum: try tex(Renderer.hdrFormat, w, h), ovTmp: try tex(Renderer.hdrFormat, w, h))
    }
}
