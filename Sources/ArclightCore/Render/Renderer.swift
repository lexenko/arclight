import CoreGraphics
import CoreText
import Foundation
import ImageIO
import Metal
import MetalKit
import simd

public final class Renderer {
    public let device: MTLDevice
    public let queue: MTLCommandQueue
    public let evaluator: Evaluator

    enum Blend { case premul, additive, premulNoCoc, none, additiveAll, depthOnly, modulate, scatter, card(CardBlend) }

    let shapePSO, texPSO, spritePSO, shadowPSO, beamPSO, poolPSO, contactPSO, conePSO: MTLRenderPipelineState
    let lightConePSO: MTLRenderPipelineState
    let poolLightPSO: MTLRenderPipelineState
    let dofPSO, brightPSO, downPSO, upPSO, finalPSO, gradedPSO, scalePSO, copyPSO: MTLRenderPipelineState
    let coverPSO, unionPSO: MTLRenderPipelineState
    let curvePSO, curveWorldPSO, curveDepthPSO, curveShadowPSO, curveCoverPSO: MTLRenderPipelineState
    let shapeWorldPSO, texWorldPSO, shapeDepthPSO, texDepthPSO: MTLRenderPipelineState
    let boxPSO: MTLRenderPipelineState
    let legacyBoxPSO: MTLRenderPipelineState
    let boxDepthPSO: MTLRenderPipelineState
    let reliefPSO, reliefDepthPSO: MTLRenderPipelineState
    let meshPSO: MTLRenderPipelineState
    let meshSkinPSO: MTLRenderPipelineState
    var meshes: [String: GPUMesh?] = [:]
    var posedCache: [String: MTLBuffer] = [:]
    let whiteTexture: MTLTexture
    let zeroTexture: MTLTexture
    let depthTest, depthWrite: MTLDepthStencilState
    struct CardPipelines {
        let shape, texture, relief: MTLRenderPipelineState
    }
    let blendedCards: [CardBlend: CardPipelines]
    enum WorldStage: Equatable { case off, color, depth, shadow, blended(CardBlend) }
    var worldStage = WorldStage.off
    var shapePipeline: MTLRenderPipelineState {
        switch worldStage {
        case .off: return shapePSO
        case .color: return shapeWorldPSO
        case .blended(let mode): return blendedCards[mode]!.shape
        case .depth: return shapeDepthPSO
        case .shadow: return studio.shapeShadow
        }
    }
    var texPipeline: MTLRenderPipelineState {
        switch worldStage {
        case .off: return texPSO
        case .color: return texWorldPSO
        case .blended(let mode): return blendedCards[mode]!.texture
        case .depth: return texDepthPSO
        case .shadow: return studio.texShadow
        }
    }
    var reliefPipeline: MTLRenderPipelineState {
        switch worldStage {
        case .blended(let mode): return blendedCards[mode]!.relief
        case .depth: return reliefDepthPSO
        case .shadow: return studio.reliefShadow
        default: return reliefPSO
        }
    }
    let studio: StudioKit
    let fx: FxKit
    let sampler: MTLSamplerState
    let glyphs: GlyphCache
    let symbolRasters: SymbolRasterCache
    let textureLoader: MTKTextureLoader
    let upcomingImages = UpcomingImages()
    var lastLookahead: Double?
    let images = PictureCache()
    var missingMovie: String?
    var movies: [String: MovieFrames] = [:]
    var missingImages: Set<String> = []
    var layouts: [TextLayoutInput: TextLayout] = [:]
    var atlases: [String: SpriteAtlas] = [:]
    var frameInstances: [String: [Instance]] = [:]
    public var draft = false
    public var only: Set<String>?

    var foreground: RGBA { RGBA.parse(evaluator.resolve("$fg")) ?? RGBA(1, 1, 1) }

    func drawable(_ nodes: [EvalNode], _ scene: Scene) -> [EvalNode] {
        var visible = nodes.filter { $0.opacity > 0.0001 }
        if visible.count != nodes.count {
            // Resolve matte dependencies before culling. A transparent matte is still a
            // mask, and fading out its last consumer must not paint it as artwork.
            var masks = Set<String>(), active = Set<String>()
            for node in nodes where !node.is3D {
                guard let id = node.props["mask"]?["node"]?.string else { continue }
                masks.insert(id)
                if node.opacity > 0.0001 { active.insert(id) }
            }
            if !masks.isEmpty {
                visible = nodes.filter { node in
                    if !node.is3D, masks.contains(node.node.id) { return active.contains(node.node.id) }
                    return node.opacity > 0.0001
                }
            }
        }
        guard let only, !only.isEmpty else { return visible }
        let parent = Dictionary(scene.nodes.map { ($0.id, $0.parent) }, uniquingKeysWith: { a, _ in a })
        func included(_ id: String) -> Bool {
            var cur: String? = id, hops = 0
            while let c = cur, hops < 64 { if only.contains(c) { return true }; cur = parent[c] ?? nil; hops += 1 }
            return false
        }
        return visible.filter { included($0.node.id) }
    }

    public func thumbnail(
        scene: Scene, project: Project, assets: URL?, layer id: String, time T: Double, width: Int
    ) throws -> CGImage {
        let (cw, _) = project.size(for: scene)
        let saved = (only, draft)
        only = [id]; draft = true
        defer { only = saved.0; draft = saved.1 }
        return try image(scene: scene, project: project, assets: assets, time: T, scale: Double(width) / Double(cw))
    }

    public internal(set) var currentAssets: URL?
    var motionTime: Double = 0
    var motionFps: Double = 30
    private var targets: RenderTargets?

    public static let hdrFormat: MTLPixelFormat = .rgba16Float
    static let cocFormat: MTLPixelFormat = .rgba16Float
    public static let outFormat: MTLPixelFormat = .bgra8Unorm_srgb
    static let coverFormat: MTLPixelFormat = .r16Float
    static let depthFormat: MTLPixelFormat = .depth32Float

    public init(evaluator: Evaluator = Evaluator()) throws {
        guard let d = MTLCreateSystemDefaultDevice(), let q = d.makeCommandQueue() else { throw RenderError.noDevice }
        device = d; queue = q; self.evaluator = evaluator
        let lib: MTLLibrary
        do { lib = try d.makeLibrary(source: ShaderSource.main, options: nil) } catch {
            throw RenderError.setup("\(error)")
        }

        func pipeline(
            _ vs: String, _ fs: String, _ formats: [MTLPixelFormat], _ blend: Blend, depth: Bool = false,
            filmGrade: Bool? = nil
        ) throws -> MTLRenderPipelineState {
            let p = MTLRenderPipelineDescriptor()
            let fragment: MTLFunction?
            if var filmGrade {
                let constants = MTLFunctionConstantValues()
                constants.setConstantValue(&filmGrade, type: .bool, index: 0)
                fragment = try lib.makeFunction(name: fs, constantValues: constants)
            } else {
                fragment = lib.makeFunction(name: fs)
            }
            guard let v = lib.makeFunction(name: vs), let f = fragment else {
                throw RenderError.setup("missing \(vs)/\(fs)")
            }
            p.vertexFunction = v; p.fragmentFunction = f
            if depth { p.depthAttachmentPixelFormat = Renderer.depthFormat }
            for (i, fmt) in formats.enumerated() {
                let a = p.colorAttachments[i]!
                a.pixelFormat = fmt
                let isCoc = i == 1
                func blendOne(over destination: MTLBlendFactor) {
                    a.isBlendingEnabled = true
                    a.sourceRGBBlendFactor = .one; a.destinationRGBBlendFactor = destination
                    a.sourceAlphaBlendFactor = .one; a.destinationAlphaBlendFactor = destination
                }
                switch blend {
                case .none: break
                case .depthOnly: a.writeMask = []
                case .premulNoCoc where isCoc, .additive where isCoc, .modulate where isCoc: a.writeMask = []
                case .premul, .premulNoCoc: blendOne(over: .oneMinusSourceAlpha)
                case .additive, .additiveAll: blendOne(over: .one)
                case .card(let mode):
                    // Premultiplied source, coverage over destination. Preserve the solid surface's focus.
                    if isCoc { a.writeMask = []; continue }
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
                    a.sourceRGBBlendFactor = .destinationColor; a.destinationRGBBlendFactor = .one
                    a.sourceAlphaBlendFactor = .zero; a.destinationAlphaBlendFactor = .one
                }
            }
            return try d.makeRenderPipelineState(descriptor: p)
        }
        let two = [Renderer.hdrFormat, Renderer.cocFormat], one = [Renderer.hdrFormat]
        shapePSO = try pipeline("shape_vs", "shape_fs", two, .premul)
        texPSO = try pipeline("tex_vs", "tex_fs", two, .premul)
        spritePSO = try pipeline("quad_vs", "sprite_fs", two, .premul, depth: true)
        shadowPSO = try pipeline("quad_vs", "sprite_fs", two, .premulNoCoc, depth: true)
        beamPSO = try pipeline("quad_vs", "beam_fs", two, .additive, depth: true)
        poolPSO = try pipeline("decal_vs", "pool_fs", two, .additive, depth: true)
        poolLightPSO = try pipeline("decal_vs", "pool_fs", two, .modulate, depth: true)
        contactPSO = try pipeline("decal_vs", "pool_fs", two, .premulNoCoc, depth: true)
        conePSO = try pipeline("cone_vs", "cone_fs", two, .additive, depth: true)
        lightConePSO = try pipeline("light_cone_vs", "light_cone_fs", two, .additive, depth: true)
        shapeWorldPSO = try pipeline("shape_vs", "shape_fs", two, .premul, depth: true)
        texWorldPSO = try pipeline("tex_vs", "tex_fs", two, .premul, depth: true)
        shapeDepthPSO = try pipeline("shape_vs", "shape_depth_fs", two, .depthOnly, depth: true)
        texDepthPSO = try pipeline("tex_vs", "tex_depth_fs", two, .depthOnly, depth: true)
        boxPSO = try pipeline("box_vs", "box_tex_fs", two, .premul, depth: true)
        legacyBoxPSO = try pipeline("tex_vs", "box_legacy_fs", two, .premul, depth: true)
        boxDepthPSO = try pipeline("box_vs", "box_depth_fs", two, .depthOnly, depth: true)
        reliefPSO = try pipeline("relief_vs", "tex_fs", two, .premul, depth: true)
        reliefDepthPSO = try pipeline("relief_vs", "tex_depth_fs", two, .depthOnly, depth: true)
        var variants: [CardBlend: CardPipelines] = [:]
        for mode in CardBlend.allCases {
            variants[mode] = try CardPipelines(
                shape: pipeline("shape_vs", "shape_fs", two, .card(mode), depth: true),
                texture: pipeline("tex_vs", "tex_fs", two, .card(mode), depth: true),
                relief: pipeline("relief_vs", "tex_fs", two, .card(mode), depth: true))
        }
        blendedCards = variants
        meshPSO = try pipeline("mesh_vs", "mesh_fs", two, .premul, depth: true)
        meshSkinPSO = try pipeline("mesh_skin_vs", "mesh_fs", two, .premul, depth: true)
        let wd = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .rgba8Unorm, width: 1, height: 1, mipmapped: false)
        guard let white = d.makeTexture(descriptor: wd) else { throw RenderError.setup("white texture") }
        var px: [UInt8] = [255, 255, 255, 255]
        white.replace(region: MTLRegionMake2D(0, 0, 1, 1), mipmapLevel: 0, withBytes: &px, bytesPerRow: 4)
        whiteTexture = white
        let zd = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .rgba8Unorm, width: 1, height: 1, mipmapped: false)
        zd.usage = [.shaderRead]; zd.storageMode = .shared
        guard let zero = d.makeTexture(descriptor: zd) else { throw RenderError.setup("zero texture") }
        var zp: [UInt8] = [0, 0, 0, 0]
        zero.replace(region: MTLRegionMake2D(0, 0, 1, 1), mipmapLevel: 0, withBytes: &zp, bytesPerRow: 4)
        zeroTexture = zero
        func depthState(write: Bool) throws -> MTLDepthStencilState {
            let ds = MTLDepthStencilDescriptor()
            ds.depthCompareFunction = .lessEqual
            ds.isDepthWriteEnabled = write
            guard let s = d.makeDepthStencilState(descriptor: ds) else { throw RenderError.setup("depth state") }
            return s
        }
        depthTest = try depthState(write: false)
        depthWrite = try depthState(write: true)
        scalePSO = try pipeline("post_vs", "scale_fs", one, .additiveAll)
        copyPSO = try pipeline("post_vs", "copy_fs", [Renderer.outFormat], .none)
        dofPSO = try pipeline("post_vs", "dof_fs", one, .none)
        brightPSO = try pipeline("post_vs", "bright_fs", one, .none)
        downPSO = try pipeline("post_vs", "down_fs", one, .none)
        upPSO = try pipeline("post_vs", "up_fs", one, .additiveAll)
        finalPSO = try pipeline("post_vs", "final_fs", [Renderer.outFormat], .none, filmGrade: false)
        gradedPSO = try pipeline("post_vs", "final_fs", [Renderer.outFormat], .none, filmGrade: true)
        coverPSO = try pipeline("tex_vs", "cover_fs", [Renderer.coverFormat], .additiveAll)
        curvePSO = try pipeline("curve_vs", "tex_fs", two, .premul)
        curveWorldPSO = try pipeline("curve_vs", "tex_fs", two, .premul, depth: true)
        curveDepthPSO = try pipeline("curve_vs", "tex_depth_fs", two, .depthOnly, depth: true)
        curveShadowPSO = try pipeline("curve_vs", "tex_depth_fs", [], .depthOnly, depth: true)
        curveCoverPSO = try pipeline("curve_vs", "cover_fs", [Renderer.coverFormat], .additiveAll)
        unionPSO = try pipeline("post_vs", "union_fs", one, .premul)
        studio = try StudioKit(
            depth: { try pipeline($0, $1, [], .depthOnly, depth: true) },
            surface: { try pipeline($0, $1, two, .premul, depth: true) },
            contact: pipeline("post_vs", "finish_contact_fs", one, .none),
            scatter: pipeline("post_vs", "scatter_fs", one, .none),
            resolve: pipeline("post_vs", "scatter_resolve_fs", one, .scatter),
            motes: pipeline("mote_vs", "mote_fs", one, .scatter, depth: true))
        fx = try FxKit(
            plain: { try pipeline("post_vs", $0, one, .none) },
            over: { try pipeline("post_vs", $0, one, .premul) },
            add: { try pipeline("post_vs", $0, one, .additiveAll) },
            jfa: { try pipeline("post_vs", $0, [FxKit.jfaFormat], .none) })

        let sd = MTLSamplerDescriptor()
        sd.minFilter = .linear; sd.magFilter = .linear; sd.mipFilter = .linear
        sd.sAddressMode = .clampToEdge; sd.tAddressMode = .clampToEdge
        sd.maxAnisotropy = 8
        sampler = d.makeSamplerState(descriptor: sd)!
        glyphs = GlyphCache(device: d)
        symbolRasters = SymbolRasterCache(device: d)
        textureLoader = MTKTextureLoader(device: d)
    }

    public func image(
        scene: Scene, project: Project, assets: URL?, time T: Double, scale: Double = 1, transparent: Bool = false
    ) throws -> CGImage {
        let (cw, ch) = project.size(for: scene)
        let (w, h) = Renderer.pixelSize(width: cw, height: ch, scale: scale)
        let t = try imageTargets(width: w, height: h)
        let od = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: Renderer.outFormat, width: w, height: h, mipmapped: false)
        od.usage = [.renderTarget, .shaderRead]; od.storageMode = .shared
        guard let out = device.makeTexture(descriptor: od), let cb = queue.makeCommandBuffer() else {
            throw RenderError.readback
        }
        encode(
            scene: scene, project: project, assets: assets, time: T, scale: scale, transparent: transparent,
            commandBuffer: cb, targets: t, output: out)
        if let missingMovie { throw RenderError.setup("Cannot decode movie \(missingMovie) at \(T)s") }
        cb.commit()
        cb.waitUntilCompleted()
        if let e = cb.error { throw RenderError.setup("\(e)") }
        return try Renderer.cgImage(from: out)
    }

    public static func pixelSize(width: Int, height: Int, scale: Double) -> (width: Int, height: Int) {
        (max(1, Int((Double(width) * scale).rounded())), max(1, Int((Double(height) * scale).rounded())))
    }

    private var smallTargets: [Int: RenderTargets] = [:]

    private func imageTargets(width w: Int, height h: Int) throws -> RenderTargets {
        let small = w * h <= 512 * 512
        let key = w << 20 | h
        if small, let t = smallTargets[key] { return t }
        if !small, let t = targets, t.width == w, t.height == h { return t }
        let t = try makeTargets(width: w, height: h)
        if small {
            if smallTargets.count >= 6 { smallTargets.removeAll() }
            smallTargets[key] = t
        } else {
            targets = t
        }
        return t
    }

    private var previewTargets: RenderTargets?
    private var previewOut: MTLTexture?

    public func encodePreview(
        scene: Scene, project: Project, assets: URL?, time T: Double, drawable: MTLTexture,
        resolution: Double, commandBuffer cb: MTLCommandBuffer
    ) {
        let (cw, _) = project.size(for: scene)
        let w = max(1, Int(Double(drawable.width) * resolution)), h = max(1, Int(Double(drawable.height) * resolution))
        if previewTargets?.width != w || previewTargets?.height != h {
            previewTargets = try? makeTargets(width: w, height: h)
        }
        guard let t = previewTargets else { return }
        let scale = Double(w) / Double(cw)
        if resolution >= 0.999 {
            encode(
                scene: scene, project: project, assets: assets, time: T, scale: scale, transparent: false,
                commandBuffer: cb, targets: t, output: drawable)
            return
        }
        if previewOut?.width != w || previewOut?.height != h {
            let d = MTLTextureDescriptor.texture2DDescriptor(
                pixelFormat: Renderer.outFormat, width: w, height: h, mipmapped: false)
            d.usage = [.renderTarget, .shaderRead]; d.storageMode = .private
            previewOut = device.makeTexture(descriptor: d)
        }
        guard let out = previewOut else { return }
        encode(
            scene: scene, project: project, assets: assets, time: T, scale: scale, transparent: false,
            commandBuffer: cb, targets: t, output: out)
        var p = SIMD4<Float>.zero
        fullscreen(cb, target: drawable, pso: copyPSO, textures: [out], params: &p)
    }

    public func makeTargets(width w: Int, height h: Int) throws -> RenderTargets {
        func tex(_ fmt: MTLPixelFormat, _ w: Int, _ h: Int) throws -> MTLTexture {
            let d = MTLTextureDescriptor.texture2DDescriptor(
                pixelFormat: fmt, width: max(w, 1), height: max(h, 1), mipmapped: false)
            d.usage = [.renderTarget, .shaderRead]; d.storageMode = .private
            guard let t = device.makeTexture(descriptor: d) else { throw RenderError.setup("textures") }
            return t
        }
        let dd = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: Renderer.depthFormat, width: max(w, 1), height: max(h, 1), mipmapped: false)
        dd.usage = [.renderTarget, .shaderRead]; dd.storageMode = .private
        guard let depth = device.makeTexture(descriptor: dd) else { throw RenderError.setup("depth texture") }
        var bloom: [MTLTexture] = []
        for i in 1...6 { bloom.append(try tex(Renderer.hdrFormat, w >> i, h >> i)) }
        return RenderTargets(
            width: w, height: h, hdrA: try tex(Renderer.hdrFormat, w, h), hdrB: try tex(Renderer.hdrFormat, w, h),
            coc: try tex(Renderer.cocFormat, w, h), bloom: bloom, accum: try tex(Renderer.hdrFormat, w, h),
            cover: try tex(Renderer.coverFormat, w, h), depth: depth,
            ovAccum: try tex(Renderer.hdrFormat, w, h), ovTmp: try tex(Renderer.hdrFormat, w, h))
    }
}
