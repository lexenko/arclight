import Foundation
import Metal
import simd

private struct ScatterU {
    var right: SIMD4<Float>
    var down: SIMD4<Float>
    var forward: SIMD4<Float>
    var depth: SIMD4<Float>
}

struct StudioFrame {
    let lights: LightsU
    let projections: [Projector]
    let maps: MTLTexture?
    let lattice: MTLTexture?
    let contact: Bool

    var scattering: Bool { maps != nil && projections.contains { $0.uniform.aperture.w > 0 } }

    var dust: Bool { maps != nil && projections.contains { $0.dust > 0 } }

    func pass(for node: EvalNode) -> SurfacePass {
        if maps != nil && (!projections.isEmpty || node.props["finish"]?.object != nil) { return .studio }
        return lights.enabled ? .lit : .unlit
    }

    func bind(_ enc: MTLRenderCommandEncoder) {
        var u = lights
        enc.setFragmentBytes(&u, length: MemoryLayout<LightsU>.stride, index: 2)
        guard let maps, let lattice else { return }
        var params = [ProjectorU](repeating: ProjectorU(), count: LightsU.limit)
        for p in projections { params[p.lightIndex] = p.uniform }
        params.withUnsafeBytes { enc.setFragmentBytes($0.baseAddress!, length: $0.count, index: 3) }
        enc.setFragmentTexture(maps, index: 1)
        enc.setFragmentTexture(lattice, index: 2)
    }
}

extension Renderer {
    func prepareLighting(
        world: [EvalNode], sky: RGBA?, ground: RGBA?, eye: SIMD3<Float>, assets: URL?, cb: MTLCommandBuffer
    ) -> StudioFrame {
        let side = draft ? 1024 : 2048
        var projections: [Projector] = []
        let lights = Renderer.worldLights(world, ambientSky: sky, ambientGround: ground, eye: eye) { index, source in
            projections.append(Projector(source: source, lightIndex: index, slice: projections.count, side: side))
        }
        let plain = StudioFrame(lights: lights, projections: [], maps: nil, lattice: nil, contact: false)
        guard !projections.isEmpty || world.contains(where: { $0.props["finish"]?.object != nil }),
            let maps = studio.shadowMaps(device: device, side: side, count: projections.count),
            let lattice = studio.lattice(device: device)
        else { return plain }

        for (slice, projector) in projections.enumerated() {
            let cam = projector.camera
            let rp = MTLRenderPassDescriptor()
            rp.depthAttachment.texture = maps
            rp.depthAttachment.slice = slice
            rp.depthAttachment.loadAction = .clear
            rp.depthAttachment.clearDepth = 1
            rp.depthAttachment.storeAction = .store
            guard let enc = cb.makeRenderCommandEncoder(descriptor: rp) else { return plain }
            enc.label = "Spotlight visibility"
            enc.setFragmentSamplerState(sampler, index: 0)
            var frame = FrameU()
            frame.misc = projector.uniform.depth
            frame.misc.z = 0  // No camera's coplanar push in the light's depth map.
            enc.setFragmentBytes(&frame, length: MemoryLayout<FrameU>.stride, index: 1)
            for n in world where n.cardBlend == nil && n.opacity >= 0.5 {
                switch n.node.type {
                case "model":
                    drawModel(n, cam: cam, pass: .shadow, assets: assets, enc: enc)
                case "box", "text", "image", "shape", "symbol":
                    drawCard(n, cam: cam, pass: .shadow, scale: 1, assets: assets, enc: enc)
                default: continue
                }
            }
            enc.endEncoding()
        }
        let contact = world.contains { ($0.props["finish"]?["contact"]?.double ?? 0) > 0 }
        return StudioFrame(lights: lights, projections: projections, maps: maps, lattice: lattice, contact: contact)
    }

    func scatterLight(
        _ rig: StudioFrame, cam: CameraState, height: Float, cb: MTLCommandBuffer, t: RenderTargets,
        into color: MTLTexture
    ) {
        // The first bloom mip is free until post. Store log eye depth beside the integrated
        // radiance so a bilateral upsample can't wash a background shaft over a foreground edge.
        let half = t.bloom[0]
        let span = max(cam.far - cam.near, 1e-3)
        var u = ScatterU(
            right: SIMD4(cam.right * (height * cam.aspect / cam.focalPx), 0),
            down: SIMD4(-cam.up * (height / cam.focalPx), 0),
            forward: SIMD4(cam.forward, draft ? 20 : 56),
            depth: SIMD4(cam.far / span, cam.near * cam.far / span, cam.near, cam.far))
        let rp = MTLRenderPassDescriptor()
        rp.colorAttachments[0].texture = half
        rp.colorAttachments[0].loadAction = .dontCare
        rp.colorAttachments[0].storeAction = .store
        guard let enc = cb.makeRenderCommandEncoder(descriptor: rp) else { return }
        enc.label = "Shadowed atmosphere"
        enc.setRenderPipelineState(studio.scatter)
        rig.bind(enc)
        enc.setFragmentTexture(t.depth, index: 0)
        enc.setFragmentBytes(&u, length: MemoryLayout<ScatterU>.stride, index: 0)
        enc.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        enc.endEncoding()
        fullscreen(
            cb, target: color, pso: studio.resolve, textures: [t.depth, half], params: &u, loadAction: .load)
    }

    // Motes carry their own optical radius. Draw after depth of field using the opaque
    // depth, so a mote in focus stays sharp against a wall that is out of focus.
    func drawMotes(
        _ rig: StudioFrame, cam: CameraState, scale: Float, cb: MTLCommandBuffer, depth: MTLTexture,
        into color: MTLTexture
    ) {
        let rp = MTLRenderPassDescriptor()
        rp.colorAttachments[0].texture = color
        rp.colorAttachments[0].loadAction = .load
        rp.colorAttachments[0].storeAction = .store
        rp.depthAttachment.texture = depth
        rp.depthAttachment.loadAction = .load
        rp.depthAttachment.storeAction = .dontCare
        guard let enc = cb.makeRenderCommandEncoder(descriptor: rp) else { return }
        enc.label = "Suspended dust"
        enc.setRenderPipelineState(studio.motes)
        enc.setDepthStencilState(depthTest)
        var lights = rig.lights
        var vp = cam.viewProj
        var lens = SIMD4(cam.focalPx * scale, cam.blur * scale, cam.focus, max(0.001, cam.focus * cam.range))
        enc.setVertexBytes(&vp, length: MemoryLayout<simd_float4x4>.stride, index: 0)
        enc.setVertexBytes(&lights, length: MemoryLayout<LightsU>.stride, index: 1)
        enc.setVertexBytes(&lens, length: MemoryLayout<SIMD4<Float>>.stride, index: 2)
        enc.setVertexTexture(rig.maps, index: 0)
        enc.setVertexTexture(rig.lattice, index: 1)
        for p in rig.projections where p.dust > 0 {
            var projector = p.uniform
            var params = SIMD2(Float(p.lightIndex), p.dust)
            enc.setVertexBytes(&projector, length: MemoryLayout<ProjectorU>.stride, index: 3)
            enc.setVertexBytes(&params, length: MemoryLayout<SIMD2<Float>>.stride, index: 4)
            enc.drawPrimitives(type: .point, vertexStart: 0, vertexCount: 64 * 64 * 64)
        }
        enc.endEncoding()
    }
}
