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
    var atlases: [SpriteAtlas.CacheKey: SpriteAtlas] = [:]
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
        let parent = scene.nodes.parentsByID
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
        let setup = try RenderSetup(device: d)
        let two = [Renderer.hdrFormat, Renderer.cocFormat], one = [Renderer.hdrFormat]
        shapePSO = try setup.pipeline("shape_vs", "shape_fs", two, .premul)
        texPSO = try setup.pipeline("tex_vs", "tex_fs", two, .premul)
        spritePSO = try setup.pipeline("quad_vs", "sprite_fs", two, .premul, depth: true)
        shadowPSO = try setup.pipeline("quad_vs", "sprite_fs", two, .premulNoCoc, depth: true)
        beamPSO = try setup.pipeline("quad_vs", "beam_fs", two, .additive, depth: true)
        poolPSO = try setup.pipeline("decal_vs", "pool_fs", two, .additive, depth: true)
        poolLightPSO = try setup.pipeline("decal_vs", "pool_fs", two, .modulate, depth: true)
        contactPSO = try setup.pipeline("decal_vs", "pool_fs", two, .premulNoCoc, depth: true)
        conePSO = try setup.pipeline("cone_vs", "cone_fs", two, .additive, depth: true)
        lightConePSO = try setup.pipeline("light_cone_vs", "light_cone_fs", two, .additive, depth: true)
        shapeWorldPSO = try setup.pipeline("shape_vs", "shape_fs", two, .premul, depth: true)
        texWorldPSO = try setup.pipeline("tex_vs", "tex_fs", two, .premul, depth: true)
        shapeDepthPSO = try setup.pipeline("shape_vs", "shape_depth_fs", two, .depthOnly, depth: true)
        texDepthPSO = try setup.pipeline("tex_vs", "tex_depth_fs", two, .depthOnly, depth: true)
        boxPSO = try setup.pipeline("box_vs", "box_tex_fs", two, .premul, depth: true)
        legacyBoxPSO = try setup.pipeline("tex_vs", "box_legacy_fs", two, .premul, depth: true)
        boxDepthPSO = try setup.pipeline("box_vs", "box_depth_fs", two, .depthOnly, depth: true)
        reliefPSO = try setup.pipeline("relief_vs", "tex_fs", two, .premul, depth: true)
        reliefDepthPSO = try setup.pipeline("relief_vs", "tex_depth_fs", two, .depthOnly, depth: true)
        blendedCards = try setup.cards(two)
        meshPSO = try setup.pipeline("mesh_vs", "mesh_fs", two, .premul, depth: true)
        meshSkinPSO = try setup.pipeline("mesh_skin_vs", "mesh_fs", two, .premul, depth: true)
        whiteTexture = try setup.singlePixel(255)
        zeroTexture = try setup.singlePixel(0)
        depthTest = try setup.depthState(write: false)
        depthWrite = try setup.depthState(write: true)
        scalePSO = try setup.pipeline("post_vs", "scale_fs", one, .additiveAll)
        copyPSO = try setup.pipeline("post_vs", "copy_fs", [Renderer.outFormat], .none)
        dofPSO = try setup.pipeline("post_vs", "dof_fs", one, .none)
        brightPSO = try setup.pipeline("post_vs", "bright_fs", one, .none)
        downPSO = try setup.pipeline("post_vs", "down_fs", one, .none)
        upPSO = try setup.pipeline("post_vs", "up_fs", one, .additiveAll)
        finalPSO = try setup.pipeline("post_vs", "final_fs", [Renderer.outFormat], .none, filmGrade: false)
        gradedPSO = try setup.pipeline("post_vs", "final_fs", [Renderer.outFormat], .none, filmGrade: true)
        coverPSO = try setup.pipeline("tex_vs", "cover_fs", [Renderer.coverFormat], .additiveAll)
        curvePSO = try setup.pipeline("curve_vs", "tex_fs", two, .premul)
        curveWorldPSO = try setup.pipeline("curve_vs", "tex_fs", two, .premul, depth: true)
        curveDepthPSO = try setup.pipeline("curve_vs", "tex_depth_fs", two, .depthOnly, depth: true)
        curveShadowPSO = try setup.pipeline("curve_vs", "tex_depth_fs", [], .depthOnly, depth: true)
        curveCoverPSO = try setup.pipeline("curve_vs", "cover_fs", [Renderer.coverFormat], .additiveAll)
        unionPSO = try setup.pipeline("post_vs", "union_fs", one, .premul)
        studio = try setup.studioKit()
        fx = try setup.effectsKit()
        sampler = try setup.sampler()
        glyphs = GlyphCache(device: d)
        symbolRasters = SymbolRasterCache(device: d)
        textureLoader = MTKTextureLoader(device: d)
    }

    public func image(
        scene: Scene, project: Project, assets: URL?, time T: Double, scale: Double = 1, transparent: Bool = false
    ) throws -> CGImage {
        let (cw, ch) = project.size(for: scene)
        guard scale.isFinite else { throw RenderError.setup("non-finite image scale") }
        let (w, h) = Renderer.pixelSize(width: cw, height: ch, scale: scale)
        let t = try imageTargets(width: w, height: h)
        guard let out = RenderTargets.texture(device, Renderer.outFormat, width: w, height: h, storage: .shared),
            let cb = queue.makeCommandBuffer()
        else {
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

    private var smallTargets: [SIMD2<Int>: RenderTargets] = [:]

    private func imageTargets(width w: Int, height h: Int) throws -> RenderTargets {
        let small = w <= (512 * 512) / h
        let key = SIMD2(w, h)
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
        guard resolution.isFinite else { return }
        let (w, h) = Renderer.pixelSize(
            width: drawable.width, height: drawable.height, scale: resolution, rounding: .towardZero)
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
            previewOut = RenderTargets.texture(device, Renderer.outFormat, width: w, height: h)
        }
        guard let out = previewOut else { return }
        encode(
            scene: scene, project: project, assets: assets, time: T, scale: scale, transparent: false,
            commandBuffer: cb, targets: t, output: out)
        var p = SIMD4<Float>.zero
        fullscreen(cb, target: drawable, pso: copyPSO, textures: [out], params: &p)
    }
}
