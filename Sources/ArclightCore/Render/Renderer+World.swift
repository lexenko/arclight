import Foundation
import Metal
import simd

// Keep these layouts in sync with WorldLight and LightsU in Shaders+Space.swift.
struct WorldLightU {
    var positionRange: SIMD4<Float> = .zero
    var colorInner: SIMD4<Float> = .zero
    var directionOuter: SIMD4<Float> = .zero
}

struct LightsU {
    static let limit = 8
    var sky: SIMD4<Float>
    var ground: SIMD4<Float>
    var eyeCount: SIMD4<Float>
    var lights = (
        WorldLightU(), WorldLightU(), WorldLightU(), WorldLightU(),
        WorldLightU(), WorldLightU(), WorldLightU(), WorldLightU()
    )

    var enabled: Bool { sky.w > 0 }
}

struct WorldLight {
    let node: EvalNode

    var projected: Bool { node.props["projector"]?.object != nil && node.props["kind"]?.string != "point" }

    var emits: Bool {
        let kind = node.props["kind"]?.string
        return kind == "point" || kind == "spot" || node.props["range"]?.double != nil || target != nil || projected
    }

    var position: SIMD3<Float> {
        let p = node.world.columns.3
        return SIMD3(p.x, p.y, p.z)
    }

    private var target: SIMD3<Float>? {
        guard let values = node.props["target"]?.doubles, values.count == 3 else { return nil }
        let p = SIMD3(Float(values[0]), Float(values[1]), Float(values[2]))
        return p.x.isFinite && p.y.isFinite && p.z.isFinite ? p : nil
    }

    var aim: (direction: SIMD3<Float>, length: Float?) {
        if let target {
            let offset = target - position
            let length = simd_length(offset)
            if length.isFinite && length > 1e-4 { return (offset / length, length) }
        }
        let z = node.world.columns.2
        let forward = SIMD3(z.x, z.y, z.z)
        let length = simd_length(forward)
        return (length.isFinite && length > 1e-4 ? forward / length : SIMD3(0, 0, 1), nil)
    }

    var range: Float { Float(node.num("range", 600)) }
    var outerAngle: Float { Float(min(max(node.num("outerAngle", 35), 0.5), 89)) * .pi / 180 }
    var color: RGBA { node.color("color") ?? RGBA(1, 1, 1) }

    var uniform: WorldLightU? {
        guard emits, range.isFinite, range >= Float.leastNormalMagnitude, node.opacity > 0 else { return nil }
        let radiance = color.linearPremultiplied(opacity: node.num("intensity", 1) * node.opacity)
        guard radiance.w > 0, radiance.x.isFinite, radiance.y.isFinite, radiance.z.isFinite,
            max(radiance.x, radiance.y, radiance.z) > 0,
            position.x.isFinite, position.y.isFinite, position.z.isFinite
        else { return nil }
        let kind = node.str("kind", target == nil && !projected ? "point" : "spot")
        let spot = kind == "spot"
        let outer = outerAngle
        let inner = min(max(Float(node.num("innerAngle", 20)) * .pi / 180, 0), outer - 0.25 * .pi / 180)
        return WorldLightU(
            positionRange: SIMD4(position, range),
            colorInner: SIMD4(radiance.x, radiance.y, radiance.z, spot ? cos(inner) : 0),
            directionOuter: SIMD4(spot ? aim.direction : .zero, spot ? cos(outer) : -1))
    }
}

extension Renderer {
    static func worldLights(
        _ nodes: [EvalNode], ambientSky: RGBA?, ambientGround: RGBA?, eye: SIMD3<Float>,
        onProjector: (Int, WorldLight) -> Void = { _, _ in }
    ) -> LightsU {
        var u = LightsU(
            sky: (ambientSky ?? RGBA(0.89, 0.94, 1)).linearPremultiplied(),
            ground: (ambientGround ?? RGBA(0.87, 0.79, 0.73)).linearPremultiplied(),
            eyeCount: SIMD4(eye, 0))
        let count = withUnsafeMutableBytes(of: &u.lights) { storage in
            let lights = storage.bindMemory(to: WorldLightU.self)
            var count = 0
            for n in nodes where n.node.type == "light" {
                let source = WorldLight(node: n)
                guard let light = source.uniform else { continue }
                if source.projected { onProjector(count, source) }
                lights[count] = light
                count += 1
                if count == LightsU.limit { break }
            }
            return count
        }
        u.eyeCount.w = Float(count)
        u.sky.w = count > 0 || ambientSky != nil || ambientGround != nil ? 1 : 0
        return u
    }

    func drawWorldContent(
        _ world: [EvalNode], rig: StudioFrame, duration: Double, time: Double, cam: CameraState,
        scale: Double, assets: URL?, enc: MTLRenderCommandEncoder
    ) {
        let batches = world.compactMap {
            InstanceBatch($0, camera: cam, evaluator: evaluator, time: time, duration: duration)
        }
        for batch in batches { drawGround(batch, cam: cam, enc: enc) }
        for n in world where n.node.type == "model" {
            drawModel(n, cam: cam, pass: rig.pass(for: n), assets: assets, enc: enc)
        }

        // Finish opaque depth before compositing transparent cards, even when a solid is listed later.
        let cards = world.filter { !["repeater", "light", "model"].contains($0.node.type) }
        for n in cards where n.cardBlend == nil {
            drawCard(n, cam: cam, pass: rig.pass(for: n), scale: scale, assets: assets, enc: enc)
        }
        let blended = cards.filter { $0.cardBlend != nil }.sorted { a, b in
            (cam.viewProj * a.world.columns.3).w > (cam.viewProj * b.world.columns.3).w
        }
        for n in blended {
            drawCard(n, cam: cam, pass: rig.pass(for: n), scale: scale, assets: assets, enc: enc)
        }

        for batch in batches { drawPools(batch, cam: cam, enc: enc) }
        let sprites = batches.compactMap { prepareSprites($0, cam: cam, scale: scale, assets: assets) }
        for sprite in sprites { drawShadows(sprite, cam: cam, enc: enc) }
        for sprite in sprites { drawSprites(sprite, cam: cam, enc: enc) }
        for batch in batches { drawBeams(batch, cam: cam, time: time, enc: enc) }
    }

    func drawQuads(
        _ quads: [QuadI], pso: MTLRenderPipelineState, camera: CameraState,
        texture: MTLTexture? = nil, enc: MTLRenderCommandEncoder
    ) {
        guard !quads.isEmpty else { return }
        let bytes = quads.count * MemoryLayout<QuadI>.stride
        enc.setRenderPipelineState(pso)
        if bytes <= 4096 {
            quads.withUnsafeBytes { enc.setVertexBytes($0.baseAddress!, length: bytes, index: 0) }
        } else {
            guard
                let buf = quads.withUnsafeBytes({
                    device.makeBuffer(bytes: $0.baseAddress!, length: bytes, options: .storageModeShared)
                })
            else { return }
            enc.setVertexBuffer(buf, offset: 0, index: 0)
        }
        var vp = camera.viewProj
        enc.setVertexBytes(&vp, length: MemoryLayout<simd_float4x4>.stride, index: 2)
        if let texture { enc.setFragmentTexture(texture, index: 0) }
        enc.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4, instanceCount: quads.count)
    }

    func compactKey(_ o: [String: JSONValue]) -> String {
        o.keys.sorted().map { "\($0)=\(o[$0]!.string ?? "\(o[$0]!)")" }.joined(separator: ",")
    }
}
