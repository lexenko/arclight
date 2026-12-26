import Foundation
import Metal

/// Create the immutable Metal state shared by all frames of one renderer.
struct RenderSetup {
    private let device: MTLDevice
    private let library: MTLLibrary

    init(device: MTLDevice) throws {
        self.device = device
        do {
            library = try device.makeLibrary(source: ShaderSource.main, options: nil)
        } catch {
            throw RenderError.setup("\(error)")
        }
    }

    enum Blend { case premul, additive, premulNoCoc, none, additiveAll, depthOnly, modulate, scatter, card(CardBlend) }

    func pipeline(
        _ vs: String, _ fs: String, _ formats: [MTLPixelFormat], _ blend: Blend, depth: Bool = false,
        filmGrade: Bool? = nil
    ) throws -> MTLRenderPipelineState {
        let p = MTLRenderPipelineDescriptor()
        let fragment: MTLFunction?
        if var filmGrade {
            let constants = MTLFunctionConstantValues()
            constants.setConstantValue(&filmGrade, type: .bool, index: 0)
            fragment = try library.makeFunction(name: fs, constantValues: constants)
        } else {
            fragment = library.makeFunction(name: fs)
        }
        guard let v = library.makeFunction(name: vs), let f = fragment else {
            throw RenderError.setup("missing \(vs)/\(fs)")
        }
        p.vertexFunction = v; p.fragmentFunction = f
        if depth { p.depthAttachmentPixelFormat = Renderer.depthFormat }
        for (index, format) in formats.enumerated() {
            let attachment = p.colorAttachments[index]!
            attachment.pixelFormat = format
            Self.configure(attachment, blend: blend, isCoc: index == 1)
        }
        return try device.makeRenderPipelineState(descriptor: p)
    }

    static func configure(_ a: MTLRenderPipelineColorAttachmentDescriptor, blend: Blend, isCoc: Bool) {
        func blendOne(over destination: MTLBlendFactor) {
            a.isBlendingEnabled = true
            a.sourceRGBBlendFactor = .one
            a.destinationRGBBlendFactor = destination
            a.sourceAlphaBlendFactor = .one
            a.destinationAlphaBlendFactor = destination
        }
        switch blend {
        case .none: break
        case .depthOnly: a.writeMask = []
        case .premulNoCoc where isCoc, .additive where isCoc, .modulate where isCoc: a.writeMask = []
        case .premul, .premulNoCoc: blendOne(over: .oneMinusSourceAlpha)
        case .additive, .additiveAll: blendOne(over: .one)
        case .card(let mode):
            // Premultiplied source, coverage over destination. Preserve the solid surface's focus.
            if isCoc { a.writeMask = []; return }
            blendOne(over: .oneMinusSourceAlpha)
            switch mode {
            case .add: a.destinationRGBBlendFactor = .one
            case .screen: a.destinationRGBBlendFactor = .oneMinusSourceColor
            case .multiply: a.sourceRGBBlendFactor = .destinationColor
            }
        case .scatter:
            blendOne(over: .oneMinusSourceAlpha)
            a.destinationRGBBlendFactor = .one
        case .modulate:
            a.isBlendingEnabled = true
            a.sourceRGBBlendFactor = .destinationColor
            a.destinationRGBBlendFactor = .one
            a.sourceAlphaBlendFactor = .zero
            a.destinationAlphaBlendFactor = .one
        }
    }

    func singlePixel(_ value: UInt8) throws -> MTLTexture {
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .rgba8Unorm, width: 1, height: 1, mipmapped: false)
        descriptor.usage = .shaderRead
        descriptor.storageMode = .shared
        guard let texture = device.makeTexture(descriptor: descriptor) else {
            throw RenderError.setup(value == 0 ? "zero texture" : "white texture")
        }
        var pixel = SIMD4<UInt8>(repeating: value)
        texture.replace(region: MTLRegionMake2D(0, 0, 1, 1), mipmapLevel: 0, withBytes: &pixel, bytesPerRow: 4)
        return texture
    }

    func depthState(write: Bool) throws -> MTLDepthStencilState {
        let ds = MTLDepthStencilDescriptor()
        ds.depthCompareFunction = .lessEqual
        ds.isDepthWriteEnabled = write
        guard let s = device.makeDepthStencilState(descriptor: ds) else { throw RenderError.setup("depth state") }
        return s
    }

    func sampler() throws -> MTLSamplerState {
        let sd = MTLSamplerDescriptor()
        sd.minFilter = .linear
        sd.magFilter = .linear
        sd.mipFilter = .linear
        sd.sAddressMode = .clampToEdge
        sd.tAddressMode = .clampToEdge
        sd.maxAnisotropy = 8
        guard let sampler = device.makeSamplerState(descriptor: sd) else { throw RenderError.setup("sampler") }
        return sampler
    }

    func cards(_ formats: [MTLPixelFormat]) throws -> [CardBlend: Renderer.CardPipelines] {
        var variants: [CardBlend: Renderer.CardPipelines] = [:]
        for mode in CardBlend.allCases {
            variants[mode] = try Renderer.CardPipelines(
                shape: pipeline("shape_vs", "shape_fs", formats, .card(mode), depth: true),
                texture: pipeline("tex_vs", "tex_fs", formats, .card(mode), depth: true),
                relief: pipeline("relief_vs", "tex_fs", formats, .card(mode), depth: true))
        }
        return variants
    }

    func studioKit() throws -> StudioKit {
        let two = [Renderer.hdrFormat, Renderer.cocFormat], one = [Renderer.hdrFormat]
        return try StudioKit(
            depth: { try pipeline($0, $1, [], .depthOnly, depth: true) },
            surface: { try pipeline($0, $1, two, .premul, depth: true) },
            contact: pipeline("post_vs", "finish_contact_fs", one, .none),
            scatter: pipeline("post_vs", "scatter_fs", one, .none),
            resolve: pipeline("post_vs", "scatter_resolve_fs", one, .scatter),
            motes: pipeline("mote_vs", "mote_fs", one, .scatter, depth: true))
    }

    func effectsKit() throws -> FxKit {
        let one = [Renderer.hdrFormat]
        return try FxKit(
            plain: { try pipeline("post_vs", $0, one, .none) },
            over: { try pipeline("post_vs", $0, one, .premul) },
            jfa: { try pipeline("post_vs", $0, [FxKit.jfaFormat], .none) })
    }
}
