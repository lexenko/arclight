import Foundation
import Metal
import simd

extension Renderer {
    func prepareSprites(_ batch: InstanceBatch, cam: CameraState, scale: Double, assets: URL?) -> SpriteBatch? {
        guard !batch.isLight,
            let atlas = atlas(batch, cam: cam, scale: scale, assets: assets)
        else { return nil }
        return SpriteBatch(batch, atlas: atlas, near: cam.near)
    }

    func drawShadows(_ sprites: SpriteBatch, cam: CameraState, enc: MTLRenderCommandEncoder) {
        let batch = sprites.batch, atlas = sprites.atlas, n = batch.node
        if let ct = n.props["contact"]?.object {
            let op = Float(ct["opacity"]?.double ?? 0.85), soft = Float(ct["softness"]?.double ?? 0.3)
            let rf = Float(ct["radius"]?.double ?? 0.17)
            var discs: [QuadI] = []
            for i in sprites.order {
                let inst = batch.instances[i], cell = atlas.cell(for: inst)
                let rr = rf * cell.height * inst.scale * batch.unitScale
                let a = op * inst.opacity * Float(n.opacity)
                discs.append(
                    QuadI(
                        pos: SIMD4(batch.world[i], 0), a: SIMD4(simd_normalize(batch.ax) * rr, 0),
                        b: SIMD4(simd_normalize(batch.az) * rr, 0),
                        uv: SIMD4(soft, 0, 0, 0), color: SIMD4(0, 0, 0, a)))
            }
            drawQuads(discs, pso: contactPSO, camera: cam, enc: enc)
        }
        guard let sh = n.props["shadow"]?.object else { return }
        let opacity = Float(sh["opacity"]?.double ?? 0.6), len = Float(sh["length"]?.double ?? 1)
        let ang = Float(sh["angle"]?.double ?? 0) * .pi / 180
        let gdir = simd_normalize(batch.az * cos(ang) + batch.ax * sin(ang)) * simd_length(batch.up)
        let litOnly = sh["litOnly"]?.bool ?? true
        var quads: [QuadI] = []
        for i in sprites.order {
            let e = sprites.edges(i), inst = batch.instances[i]
            let a = opacity * inst.opacity * Float(n.opacity) * (litOnly ? min(inst.lit, 1) : 1)
            guard a > 0.001 else { continue }
            quads.append(
                QuadI(
                    pos: SIMD4(batch.world[i], 0), a: SIMD4(e.right, 0),
                    b: SIMD4(gdir * e.cell.height * inst.scale * len, 0),
                    uv: e.cell.uv, color: SIMD4(0, 0, 0, a)))
        }
        drawQuads(quads, pso: shadowPSO, camera: cam, texture: atlas.texture, enc: enc)
    }

    func drawSprites(_ sprites: SpriteBatch, cam: CameraState, enc: MTLRenderCommandEncoder) {
        let batch = sprites.batch, atlas = sprites.atlas, n = batch.node
        if let cone = n.props["cone"]?.object {
            drawCones(cone, sprites: sprites, cam: cam, enc: enc)
        }
        let baseColor = n.color("color") ?? foreground
        let rimProp = n.props["rim"]?.double
        let rimColor = (n.color("rimColor") ?? RGBA.parse(evaluator.resolve("$fg")) ?? RGBA(0.95, 0.93, 0.88))
            .linearPremultiplied()
        var quads: [QuadI] = []
        quads.reserveCapacity(sprites.order.count)
        for i in sprites.order {
            let e = sprites.edges(i), inst = batch.instances[i]
            let c = (inst.color ?? baseColor).linearPremultiplied(opacity: Double(inst.opacity) * n.opacity)
            let rim = Float(rimProp ?? (e.cell.rimOffset > 0 ? 0.8 : 0.12))
            quads.append(
                QuadI(
                    pos: SIMD4(batch.world[i], min(inst.lit, 1) * rim), a: SIMD4(e.right, 0), b: SIMD4(e.upV, 0),
                    uv: e.cell.uv, color: c, extra: SIMD4(rimColor.x, rimColor.y, rimColor.z, e.cell.rimOffset))
            )
        }
        drawQuads(quads, pso: spritePSO, camera: cam, texture: atlas.texture, enc: enc)
    }

    private func atlas(_ batch: InstanceBatch, cam: CameraState, scale: Double, assets: URL?) -> SpriteAtlas? {
        let items = batch.items
        let maxH = items.lazy.map { Float($0["height"]?.double ?? 100) }.max() ?? 100
        let maxScale = batch.instances.lazy.map(\.scale).max() ?? 1
        let nearest = max(batch.depths.lazy.filter { $0 > cam.near }.min() ?? 1000, cam.near)
        let px = maxH * maxScale * batch.unitScale * cam.focalPx / nearest * Float(scale)
        let R = SpriteAtlas.rasterHeight(for: px)
        let images = items.compactMap { $0["src"]?.string }.map {
            SymbolRasterCache.fileDate(AssetPath.url($0, assets: assets))
        }
        let files = SymbolRasterCache.stamp(project: assets?.deletingLastPathComponent())
        let content = items.map { compactKey($0) }.joined(separator: ";")
        let key = "\(R)|\(files)|\(images.joined(separator: ","))|\(content)"
        if let a = atlases[key] { return a }
        let a = SpriteAtlas.build(items: items, rasterHeight: R, device: device, queue: queue, assets: assets)
        if atlases.count > 32 { atlases.removeAll() }
        atlases[key] = a
        return a
    }
}

extension SpriteAtlas {
    static func rasterHeight(for projectedPixels: Float) -> Int {
        let padded = projectedPixels * 1.2
        if padded >= 1024 { return 1024 }
        guard padded > 64 else { return 64 }
        return 1 << Int(ceil(log2(padded)))
    }
}
