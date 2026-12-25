import Foundation
import Metal
import simd

private extension Node {
    // Choose the bloom knee for the entire shot. A lamp switching off or leaving the
    // timeline must not suddenly make every white title glow.
    var usesEmission: Bool {
        func enabled(_ value: JSONValue?) -> Bool {
            guard let value else { return false }
            return value.double != 0
        }
        if let emission = props["emissive"], emission.isAnimated || enabled(emission.json) { return true }
        guard type == "box" else { return false }
        return EvalNode.boxFaces.contains { face in
            switch props[face] {
            case .value(let v): return enabled(v["emissive"])
            case .keys(let keys): return keys.contains { enabled($0.v["emissive"]) }
            default: return false
            }
        }
    }
}

extension Renderer {
    func encodeBloom(
        _ json: JSONValue?, nodes: [Node], source cur: MTLTexture, overlay: MTLTexture, cb: MTLCommandBuffer,
        t: RenderTargets
    ) -> Float {
        let bloomIntensity = Float(json?.double ?? json?["intensity"]?.double ?? 0)
        if bloomIntensity > 0 {
            let threshold = Float(json?["threshold"]?.double ?? 1)
            let levels = max(1, min(t.bloom.count, Int(json?["levels"]?.double ?? 5)))
            let halation = Float(min(1, max(0, json?["halation"]?.double ?? 0)))
            // Keep the legacy soft knee for existing scenes. With HDR practicals, exclude SDR whites.
            let hdr = threshold >= 1 && nodes.contains(where: \.usesEmission)
            var p = SIMD4<Float>(threshold, hdr ? 1 : 0, 1 / Float(t.width), 1 / Float(t.height))
            fullscreen(cb, target: t.bloom[0], pso: brightPSO, textures: [cur, overlay], params: &p)
            for i in 1..<levels {
                var q = SIMD4<Float>(0, 0, 1 / Float(t.bloom[i - 1].width), 1 / Float(t.bloom[i - 1].height))
                fullscreen(cb, target: t.bloom[i], pso: downPSO, textures: [t.bloom[i - 1]], params: &q)
            }
            for i in stride(from: levels - 2, through: 0, by: -1) {
                // Tint the sum of the eighth-resolution and wider mips exactly once.
                var q = SIMD4<Float>(
                    i == 1 ? halation : 0, 0, 1 / Float(t.bloom[i + 1].width), 1 / Float(t.bloom[i + 1].height))
                fullscreen(
                    cb, target: t.bloom[i], pso: upPSO, textures: [t.bloom[i + 1]], params: &q, loadAction: .load)
            }
        }
        return bloomIntensity
    }

    func grade(
        _ post: [String: JSONValue], scene: Scene, T: Double, fps: Double, aspect: Float, bloomIntensity: Float
    ) -> PostU {
        func num(_ k: String, _ d: Double) -> Float { Float(post[k]?.double ?? d) }
        let vig = post["vignette"]
        var fade = SIMD4<Float>(0, 0, 0, 1)
        if let f = post["fade"]?.object {
            let fin = f["in"]?.double ?? 0, fout = f["out"]?.double ?? 0
            var v = 1.0
            if fin > 0 { v *= Easing("inOutCubic").apply(T / fin) }
            if fout > 0 { v *= 1 - Easing("inOutCubic").apply((T - (scene.duration - fout)) / fout) }
            let c = (RGBA.parse(f["color"]) ?? evaluator.background(scene, T: T)).linearPremultiplied()
            fade = SIMD4(c.x, c.y, c.z, Float(v))
        }
        return PostU(
            a: SIMD4(
                pow(2, num("exposure", 0)), num("contrast", 1), num("saturation", 1),
                post["tonemap"]?.bool == true ? 1 : 0),
            b: SIMD4(
                Float(vig?.double ?? vig?["amount"]?.double ?? 0), Float(vig?["softness"]?.double ?? 0.6),
                num("grain", 0), Float((T * fps).rounded().truncatingRemainder(dividingBy: 997))),
            c: SIMD4(
                bloomIntensity, min(1, max(-1, num("temperature", 0))), aspect,
                post["gradeOverlay"]?.bool == true ? 1 : 0),
            d: fade,
            shadowTint: RGBA.parse(post["shadowTint"])?.linearPremultiplied() ?? .zero,
            highlightTint: RGBA.parse(post["highlightTint"])?.linearPremultiplied() ?? .zero)
    }
}
