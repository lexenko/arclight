import Foundation
import Metal
import simd

extension Renderer {
    func drawGround(_ batch: InstanceBatch, cam: CameraState, enc: MTLRenderCommandEncoder) {
        let n = batch.node
        guard let footprint = batch.footprint, let ground = n.props["ground"], ground.bool != false else { return }
        let g = ground.object ?? [:]
        let center = footprint.center
        let size: SIMD2<Float>
        if let dimensions = g["size"]?.doubles, let first = dimensions.first {
            size = SIMD2(Float(first), Float(dimensions.dropFirst().first ?? first))
        } else {
            let margin = Float(batch.items.first?["height"]?.double ?? 100) * 3
            size = footprint.size + SIMD2(repeating: margin * 2)
        }
        let color = (RGBA.parse(g["color"]) ?? RGBA(0.035, 0.035, 0.035)).linearPremultiplied(opacity: n.opacity)
        var checker = SIMD4<Float>.zero, checkerColor = SIMD4<Float>.zero
        if let ck = g["checker"], ck.bool != false {
            let o = ck.object ?? [:]
            let sp: Double = n.props["spacing"]?.doubles?.first ?? n.props["spacing"]?.double ?? 100
            let s = Float(o["size"]?.double ?? sp)
            let grid = n.str("layout", "grid") == "grid"
            let x0 = grid ? footprint.lower.x : 0, z0 = grid ? footprint.lower.y : 0
            checker = SIMD4(s, center.x - x0 + s / 2, center.z - z0 + s / 2, 0)
            checkerColor = (RGBA.parse(o["color"]) ?? RGBA(0.925, 0.906, 0.863))
                .linearPremultiplied(opacity: (o["opacity"]?.double ?? 0.045) * n.opacity)
        }
        drawShapeRaw(
            mvp: cam.viewProj * n.world * M.translate(center.x, center.y, center.z) * M.rotateX(.pi / 2),
            fill: color, size: size, aaPad: 0, enc: enc
        ) { u in
            u.checker = checker; u.checkerColor = checkerColor
        }
    }

    private func drawAmbient(_ batch: InstanceBatch, cam: CameraState, enc: MTLRenderCommandEncoder) {
        let n = batch.node
        guard let footprint = batch.footprint, let amb = n.props["ambient"]?.object else { return }
        var c = footprint.center
        if let point = amb["center"]?.doubles, let x = point.first {
            c = SIMD3(Float(x), 0, Float(point.dropFirst().first ?? 0))
        }
        let frac = batch.instances.reduce(Float(0)) { $0 + min($1.lit, 1) } / Float(batch.instances.count)
        let k = Float(amb["intensity"]?.double ?? 0.035) + Float(amb["grow"]?.double ?? 0.07) * frac
        let r = Float(amb["radius"]?.double ?? Double(max(footprint.size.x, footprint.size.y) * 0.6))
        let col = (RGBA.parse(amb["color"]) ?? RGBA(0.925, 0.906, 0.863)).linearPremultiplied()
        let q = [
            QuadI(
                pos: SIMD4(batch.worldPoint(c), 0), a: SIMD4(batch.ax * r, 0), b: SIMD4(batch.az * r, 0),
                uv: SIMD4(1, 1, 0, 0),
                color: light(col, k, alpha: min(1, k)) * Float(n.opacity))
        ]
        drawQuads(q, pso: poolPSO, camera: cam, enc: enc)
    }

    func drawPools(_ batch: InstanceBatch, cam: CameraState, enc: MTLRenderCommandEncoder) {
        drawAmbient(batch, cam: cam, enc: enc)
        let n = batch.node
        let implicitPool = batch.isLight && !WorldLight(node: n).emits
        guard let pool = n.props["pool"]?.object ?? (implicitPool ? [:] : nil) else { return }
        let additive = pool["blend"]?.string == "light"
        let itemH = batch.items.map { $0["height"]?.double ?? 100 }.max() ?? 100
        let defaultR = batch.isLight ? 150.0 : itemH * 0.55
        let r = Float(pool["radius"]?.double ?? defaultR)
        let col = (RGBA.parse(pool["color"]) ?? RGBA(1, 1, 1)).linearPremultiplied()
        let intensity = Float(pool["intensity"]?.double ?? 1.2)
        let soft = Float(pool["softness"]?.double ?? 0.5), falloff = Float(pool["falloff"]?.double ?? 1)
        let spill = pool["spill"]?.object
        let spillR = Float(spill?["radius"]?.double ?? 3), spillK = Float(spill?["intensity"]?.double ?? 0.16)
        var quads: [QuadI] = [], spills: [QuadI] = []
        for (i, inst) in batch.instances.enumerated() where inst.lit > 0.001 && batch.depths[i] > cam.near {
            let k = inst.lit * intensity * inst.opacity * Float(n.opacity)
            let rr = r * inst.scale
            quads.append(
                QuadI(
                    pos: SIMD4(batch.world[i], 0), a: SIMD4(batch.ax * rr, 0), b: SIMD4(batch.az * rr, 0),
                    uv: SIMD4(soft, falloff, 0, 0), color: light(col, k, alpha: additive ? 0 : min(1, k))))
            if spill != nil {
                let ks = inst.lit * spillK * inst.opacity * Float(n.opacity)
                spills.append(
                    QuadI(
                        pos: SIMD4(batch.world[i], 0), a: SIMD4(batch.ax * rr * spillR, 0),
                        b: SIMD4(batch.az * rr * spillR, 0),
                        uv: SIMD4(1, 1.5, 0, 0), color: light(col, ks, alpha: additive ? 0 : min(1, ks))))
            }
        }
        let pso = additive ? poolLightPSO : poolPSO
        drawQuads(spills, pso: pso, camera: cam, enc: enc)
        drawQuads(quads, pso: pso, camera: cam, enc: enc)
    }

    func drawBeams(_ batch: InstanceBatch, cam: CameraState, time: Double, enc: MTLRenderCommandEncoder) {
        let n = batch.node
        // Authored shafts draw in world space from the fixture. Legacy beams
        // still rise along local up from the centre of their floor pool.
        if batch.isLight {
            let source = WorldLight(node: n)
            if source.emits || n.props["cone"]?.object != nil {
                drawLightShafts(source, time: time, cam: cam, enc: enc)
                return
            }
        }
        guard let beam = n.props["beam"]?.object else { return }
        let h = Float(beam["height"]?.double ?? 900), w = Float(beam["width"]?.double ?? 160)
        let intensity = Float(beam["intensity"]?.double ?? 0.12)
        let col = (RGBA.parse(beam["color"]) ?? RGBA(1, 1, 1)).linearPremultiplied()
        var quads: [QuadI] = []
        for (i, inst) in batch.instances.enumerated() where inst.lit > 0.001 && batch.depths[i] > cam.near {
            let k = inst.lit * intensity * inst.opacity * Float(n.opacity)
            quads.append(
                QuadI(
                    pos: SIMD4(batch.world[i], 0), a: SIMD4(batch.billboard * w * batch.unitScale * inst.scale, 0),
                    b: SIMD4(batch.up * h, 0),
                    uv: .zero, color: light(col, k, alpha: 0)))
        }
        drawQuads(quads, pso: beamPSO, camera: cam, enc: enc)
    }

    private func drawLightShafts(
        _ source: WorldLight, time: Double, cam: CameraState, enc: MTLRenderCommandEncoder
    ) {
        let n = source.node
        let aim = source.aim
        let origin = source.position
        let reach = aim.length ?? (source.emits && source.range > 0 ? source.range : 900)
        if let beam = n.props["beam"]?.object {
            let length = Float(beam["height"]?.double ?? Double(reach))
            let axis = aim.direction * length
            let across = simd_cross(aim.direction, cam.position - (origin + axis * 0.5))
            let right = simd_length_squared(across) > 1e-6 ? simd_normalize(across) : cam.right
            let width = Float(beam["width"]?.double ?? 160)
            let intensity = (beam["intensity"]?.double ?? 0.12) * n.opacity
            if length.isFinite && length > 0 && width.isFinite && width > 0 && intensity > 0 {
                let color = (RGBA.parse(beam["color"]) ?? source.color).linearPremultiplied(opacity: intensity)
                let quad = QuadI(
                    pos: SIMD4(origin, 0), a: SIMD4(right * width, 0), b: SIMD4(axis, 0),
                    uv: SIMD4(0, 1, 1, 0), color: SIMD4(color.x, color.y, color.z, 0),
                    extra: SIMD4(Float(time), 0, 0, 1))
                drawQuads([quad], pso: beamPSO, camera: cam, enc: enc)
            }
        }
        if let cone = n.props["cone"]?.object {
            drawLightCone(cone, source: source, aim: aim.direction, reach: reach, time: time, cam: cam, enc: enc)
        }
    }

    private func light(_ c: SIMD4<Float>, _ k: Float, alpha: Float) -> SIMD4<Float> {
        SIMD4(c.x * k, c.y * k, c.z * k, alpha)
    }
}
