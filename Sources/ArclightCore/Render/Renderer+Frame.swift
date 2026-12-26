import Foundation
import Metal
import simd

extension Renderer {
    public func encode(
        scene: Scene, project: Project, assets: URL?, time T: Double, scale: Double, transparent: Bool,
        commandBuffer cb: MTLCommandBuffer, targets t: RenderTargets, output: MTLTexture
    ) {
        missingMovie = nil
        evaluator.variant = project.activeVariant
        evaluator.theme = scene.theme(over: project.theme)
        currentAssets = assets
        let (cw, ch) = project.size(for: scene)
        let W = Float(cw), H = Float(ch)
        let fps = scene.fps ?? project.fps
        evaluator.fps = fps
        motionTime = T
        motionFps = fps
        let nodes = drawable(evaluator.evaluate(scene, T: T), scene)
        let overlay = nodes.filter { !$0.is3D }
        let post = evaluator.sceneValue(scene.post, scene, T: T)?.object ?? [:]
        let proj = M.ortho(width: W, height: H)
        let parentOf = Dictionary(scene.nodes.map { ($0.id, $0.parent) }, uniquingKeysWith: { a, _ in a })

        var cur: MTLTexture
        let mb = post["motionBlur"]
        let samples = draft ? 1 : max(1, min(16, Int(mb?.double ?? mb?["samples"]?.double ?? 1)))
        let overlayBlur = samples > 1 && mb?["overlay"]?.bool == true
        var ovTarget: MTLTexture
        if samples > 1 {
            let shutter = mb?["shutter"]?.double ?? 0.5
            var w = SIMD4<Float>(1 / Float(samples), 0, 0, 0)
            for i in 0..<samples {
                let ti = max(0, T + (Double(i) / Double(samples - 1) - 0.5) * shutter / fps)
                let sceneNodes = i == samples / 2 ? nodes : drawable(evaluator.evaluate(scene, T: ti), scene)
                let src = renderWorld(
                    scene: scene, nodes: sceneNodes.filter(\.is3D), T: ti, W: W, H: H, scale: scale,
                    transparent: transparent, assets: assets, cb: cb, t: t)
                fullscreen(
                    cb, target: t.accum, pso: scalePSO, textures: [src], params: &w, loadAction: i == 0 ? .clear : .load
                )
                if overlayBlur {
                    motionTime = ti
                    renderOverlay(
                        sceneNodes.filter { !$0.is3D }, into: t.ovTmp, world: src, proj: proj, scale: scale,
                        assets: assets, cb: cb, t: t, divisor: 1, parentOf: parentOf, depth: 0)
                    fullscreen(
                        cb, target: t.ovAccum, pso: scalePSO, textures: [t.ovTmp], params: &w,
                        loadAction: i == 0 ? .clear : .load)
                }
            }
            cur = t.accum
            if overlayBlur {
                ovTarget = t.ovAccum
            } else {
                ovTarget = cur === t.hdrA ? t.hdrB : t.hdrA
                renderOverlay(
                    overlay, into: ovTarget, world: cur, proj: proj, scale: scale, assets: assets, cb: cb, t: t,
                    divisor: 1, parentOf: parentOf, depth: 0)
            }
        } else {
            cur = renderWorld(
                scene: scene, nodes: nodes.filter(\.is3D), T: T, W: W, H: H, scale: scale,
                transparent: transparent, assets: assets, cb: cb, t: t)
            ovTarget = cur === t.hdrA ? t.hdrB : t.hdrA
            renderOverlay(
                overlay, into: ovTarget, world: cur, proj: proj, scale: scale, assets: assets, cb: cb, t: t,
                divisor: 1, parentOf: parentOf, depth: 0)
        }
        motionTime = T

        let bloomIntensity = encodeBloom(
            post["bloom"], nodes: scene.nodes, source: cur, overlay: ovTarget, cb: cb, t: t)
        var pu = grade(post, scene: scene, T: T, fps: fps, aspect: W / H, bloomIntensity: bloomIntensity)
        let graded = pu.c.y != 0 || pu.shadowTint.w > 0 || pu.highlightTint.w > 0
        fullscreen(
            cb, target: output, pso: graded ? gradedPSO : finalPSO, textures: [cur, t.bloom[0], ovTarget], params: &pu)
    }

    // Draws a stack of 2D layers (a whole overlay, or one group's precomposed subtree) into target.
    // `divisor` removes an ancestor group's baked opacity so a precomp can apply it once at composite time.
    func renderOverlay(
        _ stack: [EvalNode], into target: MTLTexture, world: MTLTexture, proj: simd_float4x4, scale: Double,
        assets: URL?, cb: MTLCommandBuffer, t: RenderTargets, divisor: Double, parentOf: [String: String?], depth: Int
    ) {
        var ou = FrameU()
        func overlayPass(clear: Bool) -> MTLRenderCommandEncoder? {
            let enc = pass(cb, color: target, clear: clear ? .zero : nil, coc: t.coc, clearCoc: false)
            enc?.setFragmentSamplerState(sampler, index: 0)
            enc?.setFragmentBytes(&ou, length: MemoryLayout<FrameU>.stride, index: 1)
            return enc
        }
        var enc = overlayPass(clear: true)
        let (maskIds, clipBases) = Renderer.maskAndClipBases(stack)
        let byId = Dictionary(stack.map { ($0.node.id, $0) }, uniquingKeysWith: { a, _ in a })
        let precompIds = Set(stack.filter { Renderer.groupNeedsPrecomp($0) }.map { $0.node.id })
        var consumed = Set<String>()
        for pid in precompIds {
            for d in stack where Renderer.isUnder(d, ancestor: pid, parentOf: parentOf) {
                consumed.insert(d.node.id)
            }
        }
        var hasBase = false
        for n in stack {
            guard let e = enc else { break }
            if consumed.contains(n.node.id) || maskIds.contains(n.node.id) { continue }
            if precompIds.contains(n.node.id) {
                let desc = stack.filter { Renderer.isUnder($0, ancestor: n.node.id, parentOf: parentOf) }
                let isBase = clipBases.contains(n.node.id)
                let clips = n.props["clip"]?.bool == true && hasBase
                e.endEncoding()
                if let gx = try? fx.groupTargets(device: device, width: t.width, height: t.height, depth: depth) {
                    drawGroupPrecomp(
                        n, descendants: desc, x: gx, into: target, world: world, divisor: divisor,
                        clipBase: clips ? gx.base : nil,
                        maskNode: n.props["mask"]?["node"]?.string.flatMap { byId[$0] },
                        depth: depth, proj: proj, scale: scale, assets: assets, cb: cb, t: t, parentOf: parentOf)
                    if isBase { blit(cb, from: gx.comp, to: gx.base); hasBase = true }
                }
                enc = overlayPass(clear: false)
                continue
            }
            var m = n
            m.opacity = n.opacity / divisor
            let isBase = clipBases.contains(n.node.id)
            let clips = m.props["clip"]?.bool == true && hasBase
            if isBase || clips || Renderer.needsEffects(m) {
                e.endEncoding()
                let fxT = try? fx.targets(device: device, width: t.width, height: t.height)
                drawWithEffects(
                    m, proj: proj, scale: scale, assets: assets, cb: cb, t: t, target: target, world: world,
                    clipBase: clips ? fxT?.base : nil,
                    maskNode: m.props["mask"]?["node"]?.string.flatMap { byId[$0] })
                if isBase, let x = fxT { blit(cb, from: x.comp, to: x.base); hasBase = true }
                enc = overlayPass(clear: false)
                continue
            }
            if m.props["clip"]?.bool != true { hasBase = false }
            let mvp = proj * m.world
            let px = Float(scale) * M.maxScale(m.world)
            if m.node.type == "text" && glyphsTouch(m, pxScale: px) {
                e.endEncoding()
                drawTextUnion(m, mvp: mvp, pxScale: px, cb: cb, t: t, target: target)
                enc = overlayPass(clear: false)
                continue
            }
            switch m.node.type {
            case "shape": drawShape(m, mvp: mvp, pxScale: px, enc: e)
            case "text": drawText(m, mvp: mvp, pxScale: px, enc: e)
            case "image": drawImage(m, mvp: mvp, assets: assets, enc: e)
            case "symbol": drawSymbol(m, mvp: mvp, pxScale: px, assets: assets, enc: e)
            default: break
            }
        }
        enc?.endEncoding()
    }

    func renderWorld(
        scene: Scene, nodes world: [EvalNode], T: Double, W: Float, H: Float, scale: Double, transparent: Bool,
        assets: URL?, cb: MTLCommandBuffer, t: RenderTargets
    ) -> MTLTexture {
        let cam = CameraState.make(evaluator.sceneValue(scene.camera, scene, T: T), width: W, height: H, time: T)
        let fog = evaluator.sceneValue(scene.fog, scene, T: T)?.object
        let bg = transparent ? SIMD4<Float>(0, 0, 0, 0) : evaluator.background(scene, T: T).linearPremultiplied()
        let dofOn = cam.blur > 0 && !world.isEmpty

        var fu = FrameU()
        fu.dof = SIMD4(cam.blur, cam.focus, cam.range, dofOn ? 1 : 0)
        if let fog {
            fu.fogColor = (RGBA.parse(fog["color"]) ?? evaluator.background(scene, T: T)).linearPremultiplied()
            fu.fog = SIMD4(Float(fog["near"]?.double ?? 1000), Float(fog["far"]?.double ?? 5000), 1, -1)
            if let density = fog["density"]?.double { fu.fog.w = Float(max(0, density)) }
            if let falloff = fog["heightFalloff"]?.double, falloff > 0 {
                // Screen pixel -> world ray Y per unit of view depth, including pitch and roll.
                let dx = cam.right.y * W / cam.focalPx, dy = -cam.up.y * H / cam.focalPx
                fu.heightRay = SIMD4(
                    dx / Float(t.width), dy / Float(t.height), cam.forward.y - (dx + dy) / 2,
                    cam.position.y - Float(fog["horizonY"]?.double ?? 0))
            }
        }

        let span = max(cam.far - cam.near, 1e-3)
        fu.misc = SIMD4(
            cam.far / span, cam.near * cam.far / span, Renderer.coplanarPush,
            Float(max(0, fog?["heightFalloff"]?.double ?? 0)))

        let rig = prepareLighting(
            world: world, sky: RGBA.parse(evaluator.sceneValue(scene.ambientSky, scene, T: T)),
            ground: RGBA.parse(evaluator.sceneValue(scene.ambientGround, scene, T: T)),
            eye: cam.position, assets: assets, cb: cb)
        if let enc = pass(
            cb, color: t.hdrA, clear: bg, coc: t.coc, clearCoc: true, depth: t.depth,
            storeDepth: rig.contact || rig.scattering || rig.dust)
        {
            enc.setFragmentSamplerState(sampler, index: 0)
            enc.setFragmentBytes(&fu, length: MemoryLayout<FrameU>.stride, index: 1)
            rig.bind(enc)
            if rig.maps != nil {
                var pixel = PixelRays(cam, scale: Float(scale))
                enc.setFragmentBytes(&pixel, length: MemoryLayout<PixelRays>.stride, index: 5)
            }
            enc.setDepthStencilState(depthTest)
            frameInstances.removeAll(keepingCapacity: true)
            let instancers = world.filter { $0.node.type == "repeater" || $0.node.type == "light" }
            let models = world.filter { $0.node.type == "model" }
            let cards = world.filter { !["repeater", "light", "model"].contains($0.node.type) }
            // Finish opaque depth before compositing transparent cards, even when a solid is listed later.
            let blended = cards.filter { $0.cardBlend != nil }.sorted { a, b in
                (cam.viewProj * a.world.columns.3).w > (cam.viewProj * b.world.columns.3).w
            }
            for phase in WorldPhase.allCases {
                if phase == .pools {
                    for n in models { drawModel(n, cam: cam, pass: rig.pass(for: n), assets: assets, enc: enc) }
                    for n in cards where n.cardBlend == nil {
                        drawCard(n, cam: cam, pass: rig.pass(for: n), scale: scale, assets: assets, enc: enc)
                    }
                    for n in blended {
                        drawCard(n, cam: cam, pass: rig.pass(for: n), scale: scale, assets: assets, enc: enc)
                    }
                }
                for n in instancers {
                    drawInstancer(n, phase: phase, cam: cam, scene: scene, T: T, scale: scale, assets: assets, enc: enc)
                }
            }
            enc.endEncoding()
        }

        var result = t.hdrA, scratch = t.hdrB
        if rig.contact {
            var p = SIMD4(fu.misc.x, fu.misc.y, cam.focalPx * Float(scale), draft ? 16 : 40)
            fullscreen(cb, target: scratch, pso: studio.contact, textures: [result, t.depth, t.coc], params: &p)
            swap(&result, &scratch)
        }
        if rig.scattering { scatterLight(rig, cam: cam, height: H, cb: cb, t: t, into: result) }
        if dofOn {
            var p = SIMD4<Float>(Float(scale), cam.blur * Float(scale), 1 / Float(t.width), 1 / Float(t.height))
            fullscreen(cb, target: scratch, pso: dofPSO, textures: [result, t.coc], params: &p)
            result = scratch
        }
        if rig.dust { drawMotes(rig, cam: cam, scale: Float(scale), cb: cb, depth: t.depth, into: result) }
        return result
    }

    func pass(
        _ cb: MTLCommandBuffer, color: MTLTexture, clear: SIMD4<Float>?, coc: MTLTexture, clearCoc: Bool,
        depth: MTLTexture? = nil, storeDepth: Bool = false
    ) -> MTLRenderCommandEncoder? {
        let rp = MTLRenderPassDescriptor()
        if let depth {
            rp.depthAttachment.texture = depth
            rp.depthAttachment.loadAction = .clear
            rp.depthAttachment.clearDepth = 1
            rp.depthAttachment.storeAction = storeDepth ? .store : .dontCare
        }
        rp.colorAttachments[0].texture = color
        if let c = clear {
            rp.colorAttachments[0].loadAction = .clear
            rp.colorAttachments[0].clearColor = MTLClearColor(
                red: Double(c.x), green: Double(c.y), blue: Double(c.z), alpha: Double(c.w))
        } else {
            rp.colorAttachments[0].loadAction = .load
        }
        rp.colorAttachments[0].storeAction = .store
        rp.colorAttachments[1].texture = coc
        rp.colorAttachments[1].loadAction = clearCoc ? .clear : .dontCare
        rp.colorAttachments[1].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
        rp.colorAttachments[1].storeAction = clearCoc ? .store : .dontCare
        return cb.makeRenderCommandEncoder(descriptor: rp)
    }

    func fullscreen<P>(
        _ cb: MTLCommandBuffer, target: MTLTexture, pso: MTLRenderPipelineState, textures: [MTLTexture],
        params: inout P, loadAction: MTLLoadAction = .dontCare, scissor: MTLScissorRect? = nil
    ) {
        let rp = MTLRenderPassDescriptor()
        rp.colorAttachments[0].texture = target
        rp.colorAttachments[0].loadAction = loadAction
        rp.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
        rp.colorAttachments[0].storeAction = .store
        guard let enc = cb.makeRenderCommandEncoder(descriptor: rp) else { return }
        enc.setRenderPipelineState(pso)
        if let scissor { enc.setScissorRect(scissor) }
        for (i, tx) in textures.enumerated() { enc.setFragmentTexture(tx, index: i) }
        enc.setFragmentSamplerState(sampler, index: 0)
        withUnsafeBytes(of: &params) { enc.setFragmentBytes($0.baseAddress!, length: $0.count, index: 0) }
        enc.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        enc.endEncoding()
    }

    static let coplanarPush: Float = 0.0005

    func drawCard(
        _ n: EvalNode, cam: CameraState, pass: SurfacePass, scale: Double, assets: URL?, enc: MTLRenderCommandEncoder
    ) {
        let mvp = cam.viewProj * n.world
        var px = pxScale(n, cam: cam, scale: scale)
        // Off-camera casters can be very close to the emitter. Bound mask rasterization.
        if pass == .shadow { px = min(px, 2048 / max(1, Float(n.num("size", 100)))) }
        defer { worldStage = .off }
        let stages: [WorldStage] = pass == .shadow ? [.shadow] : n.cardBlend.map { [.blended($0)] } ?? [.color, .depth]
        for stage in stages {
            worldStage = stage
            enc.setDepthStencilState(stage == .depth || stage == .shadow ? depthWrite : depthTest)
            switch n.node.type {
            case "shape": drawShape(n, mvp: mvp, pxScale: px, enc: enc)
            case "text": drawText(n, mvp: mvp, pxScale: px, enc: enc)
            case "image": drawImage(n, mvp: mvp, assets: assets, enc: enc)
            case "symbol": drawSymbol(n, mvp: mvp, pxScale: px, assets: assets, enc: enc)
            case "box": drawBox(n, cam: cam, pass: pass, assets: assets, enc: enc)
            default: break
            }
        }
        enc.setDepthStencilState(depthTest)
    }

    func pxScale(_ n: EvalNode, cam: CameraState, scale: Double) -> Float {
        let c = n.world.columns.3
        let depth = max(cam.depth(SIMD3(c.x, c.y, c.z)), cam.near)
        return Float(scale) * M.maxScale(n.world) * cam.focalPx / depth
    }
}
