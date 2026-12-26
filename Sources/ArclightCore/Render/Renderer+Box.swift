import Foundation
import Metal
import simd

struct BoxU {
    var mvp: simd_float4x4
    var world: simd_float4x4
    var rect: SIMD4<Float>
    var color: SIMD4<Float>
    var normal: SIMD4<Float>
    var light: SIMD4<Float>
    var params: SIMD4<Float>
}

extension Renderer {
    struct BoxFace: Equatable {
        let name: String
        let center: SIMD3<Float>
        let normal: SIMD3<Float>
        let right: SIMD3<Float>, down: SIMD3<Float>
        let size: SIMD2<Float>

        var matrix: simd_float4x4 {
            simd_float4x4(columns: (SIMD4(right, 0), SIMD4(down, 0), SIMD4(normal, 0), SIMD4(center, 1)))
        }
    }

    static func boxFaces(_ s: SIMD3<Float>, inside: Bool) -> [BoxFace] {
        let (w, h, d) = (s.x, s.y, s.z)
        let x = SIMD3<Float>(1, 0, 0), y = SIMD3<Float>(0, 1, 0), z = SIMD3<Float>(0, 0, 1)
        let faces: [(String, SIMD3<Float>, SIMD3<Float>, SIMD3<Float>, SIMD2<Float>)] = [
            ("front", -z, x, y, SIMD2(w, h)),
            ("back", z, -x, y, SIMD2(w, h)),
            ("left", -x, -z, y, SIMD2(d, h)),
            ("right", x, z, y, SIMD2(d, h)),
            ("top", -y, x, -z, SIMD2(w, d)),
            ("bottom", y, -x, -z, SIMD2(w, d)),
        ]
        return faces.map { name, n, r, dn, size in
            let half = SIMD3(w, h, d) / 2
            return BoxFace(
                name: name, center: n * half, normal: n, right: inside ? -r : r, down: dn, size: size)
        }
    }

    func drawBox(_ n: EvalNode, cam: CameraState, pass: SurfacePass, assets: URL?, enc: MTLRenderCommandEncoder) {
        let sz = n.props["size"]?.doubles ?? [400, 400, 400]
        guard sz.count >= 3 else { return }
        let size = SIMD3(Float(sz[0]), Float(sz[1]), Float(sz[2]))
        guard size.x > 0, size.y > 0, size.z > 0 else { return }
        let inside = n.bool("inside", false)
        let base = n.color("color") ?? foreground
        let shade = Float(min(max(n.num("shade", 0.3), 0), 1))
        let roughness = Float(min(max(n.num("roughness", 0.7), 0), 1))
        let l = n.props["light"]?.doubles ?? [-0.4, -1, -0.6]
        var toLight = l.count >= 3 ? SIMD3(Float(l[0]), Float(l[1]), Float(l[2])) : SIMD3(-0.4, -1, -0.6)
        toLight = simd_length(toLight) > 1e-6 ? simd_normalize(toLight) : SIMD3(0, -1, 0)

        let depth = worldStage == .depth
        let lit = pass != .unlit
        switch pass {
        case .unlit: enc.setRenderPipelineState(depth ? texDepthPSO : legacyBoxPSO)
        case .lit: enc.setRenderPipelineState(depth ? boxDepthPSO : boxPSO)
        case .shadow: enc.setRenderPipelineState(studio.boxShadow)
        case .studio:
            enc.setRenderPipelineState(depth ? boxDepthPSO : studio.box)
            if !depth {
                var finish = FinishU(n)
                enc.setFragmentBytes(&finish, length: MemoryLayout<FinishU>.stride, index: 4)
            }
        }
        for f in Renderer.boxFaces(size, inside: inside) {
            let spec = n.props[f.name]
            if spec?.bool == false { continue }
            let world = n.world * f.matrix
            let c = world.columns.3
            let centerW = SIMD3(c.x, c.y, c.z)
            let nw = world.columns.2
            var normalW = SIMD3(nw.x, nw.y, nw.z)
            if lit {
                let r = world.columns.0, d = world.columns.1
                let geometric = simd_cross(SIMD3(r.x, r.y, r.z), SIMD3(d.x, d.y, d.z))
                normalW = simd_dot(geometric, normalW) < 0 ? -geometric : geometric
            }
            normalW = simd_length(normalW) > 1e-9 ? simd_normalize(normalW) : normalW
            let facing = simd_dot(normalW, cam.position - centerW)
            if inside ? facing >= 0 : facing <= 0 { continue }
            let normal = inside ? -normalW : normalW
            let src = spec?["src"]?.string
            let col = RGBA.parse(spec?["color"]) ?? (src == nil ? base : RGBA(1, 1, 1))
            var lin = col.linearPremultiplied(opacity: n.opacity)
            let tex = src.flatMap { texture(src: $0, assets: assets) } ?? whiteTexture
            let tile = spec?["tile"]?.doubles ?? [1, 1]
            let tx = Float(tile.first ?? 1), ty = Float(tile.count > 1 ? tile[1] : tile.first ?? 1)
            let rect = SIMD4(-f.size.x / 2, -f.size.y / 2, f.size.x, f.size.y)
            let mvp = cam.viewProj * world
            if !lit {
                let b =
                    1 - shade + shade * min(max(0.5 + 0.5 * simd_dot(normal, toLight), 0), 1) + n.faceEmission(f.name)
                lin.x *= b; lin.y *= b; lin.z *= b
                var u = TexU(
                    mvp: mvp, unit: matrix_identity_float4x4, rect: rect, color: lin, clip: TexU.noClip,
                    mode: SIMD4(1, tx, ty, 0))
                drawTexturedQuad(&u, texture: tex, enc: enc)
                continue
            }
            var u = BoxU(
                mvp: mvp, world: world, rect: rect, color: lin, normal: SIMD4(normal, 0), light: SIMD4(toLight, shade),
                params: SIMD4(tx, ty, roughness, n.faceEmission(f.name)))
            enc.setVertexBytes(&u, length: MemoryLayout<BoxU>.stride, index: 0)
            enc.setFragmentBytes(&u, length: MemoryLayout<BoxU>.stride, index: 0)
            enc.setFragmentTexture(tex, index: 0)
            enc.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4)
        }
    }
}
