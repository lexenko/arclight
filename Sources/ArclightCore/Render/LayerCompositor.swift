import Foundation
import Metal
import simd

/// Metal parameter layouts correspond to Shaders+Effects.swift.
private struct FxBoil { var amplitude, seed, cell: Float }
private struct FxKey { var color, p: SIMD4<Float> }
private struct FxDuotone { var shadow, highlight: SIMD4<Float> }
private struct FxAdjust { var p0, p1: SIMD4<Float> }
private struct FxTint { var c, p: SIMD4<Float> }
private struct FxGrain { var p: SIMD4<Float> }

/// Composites either an isolated leaf (opacity already applied) or a whole group.
/// The completed layer stays in buffers.comp for use as the next clipping base.
struct LayerCompositor {
    let frame: OverlayFrame
    let buffers: FxKit.Targets
    let region: MTLScissorRect

    private var fx: FxKit { frame.renderer.fx }
    private var scale: Float { Float(frame.scale) }
    private var texel: SIMD2<Float> { SIMD2(1 / Float(buffers.width), 1 / Float(buffers.height)) }
    private static let blendModes: [String: Float] = [
        "normal": 0, "multiply": 1, "screen": 2, "overlay": 3, "softLight": 4, "add": 5, "color": 6,
    ]

    func compose(
        _ n: EvalNode, opacity: Double, clipBase: MTLTexture?, mask: EvalNode?, target: MTLTexture, world: MTLTexture
    ) {
        let effects = n.props["effects"]?.object ?? [:]
        let layer = filteredLayer(n, blur: effects["blur"]?.double)
        drawBacking(effects, behind: layer)
        over(layer, onto: buffers.comp)
        finish(n, opacity: opacity, clipBase: clipBase, mask: mask)
        let mode = Self.blendModes[n.props["blend"]?.string ?? "normal"] ?? 0
        if mode == 0 {
            over(buffers.comp, onto: target)
        } else {
            pass(fx.blend, [target, buffers.comp, world], into: buffers.tmp, SIMD4(mode, 0, 0, 0))
            frame.renderer.blit(frame.cb, from: buffers.tmp, to: target, region: region)
        }
    }

    private func pass<P>(
        _ pipeline: MTLRenderPipelineState, _ sources: [MTLTexture], into target: MTLTexture, _ parameters: P,
        load: MTLLoadAction = .clear, scissor: MTLScissorRect? = nil
    ) {
        var p = parameters
        frame.renderer.fullscreen(
            frame.cb, target: target, pso: pipeline, textures: sources, params: &p,
            loadAction: load, scissor: scissor ?? region)
    }

    private func over(_ layer: MTLTexture, onto target: MTLTexture, intensity: Float = 1) {
        pass(fx.over, [layer], into: target, SIMD4(intensity, 0, 0, 0), load: .load)
    }

    private func seed(_ rate: Double) -> Float {
        rate > 0 ? Float((frame.renderer.motionTime * rate).rounded(.down)) : 0
    }

    private func spare(for layer: MTLTexture) -> MTLTexture { layer === buffers.a ? buffers.b : buffers.a }

    private func filteredLayer(_ n: EvalNode, blur: Double?) -> MTLTexture {
        var layer = buffers.layer
        func filter<P>(_ pipeline: MTLRenderPipelineState, _ params: P) {
            let output = spare(for: layer)
            pass(pipeline, [layer], into: output, params)
            layer = output
        }

        if let b = n.props["boil"]?.object, let amount = b["amount"]?.double, amount > 0 {
            let value = Float(amount)
            filter(
                fx.boil,
                FxBoil(
                    amplitude: value * scale, seed: seed(b["rate"]?.double ?? 8), cell: max(value * 4, 8) * scale))
        }
        if let k = n.props["key"]?.object {
            filter(
                fx.key,
                FxKey(
                    color: Renderer.straightLinear(RGBA.parse(k["color"]) ?? RGBA(1, 1, 1)),
                    p: SIMD4(
                        k["mode"]?.string == "luma" ? 1 : 0, Float(k["tolerance"]?.double ?? 0.1),
                        Float(k["softness"]?.double ?? 0.1), k["invert"]?.bool == true ? 1 : 0)))
        }
        if let d = n.props["duotone"]?.object {
            filter(
                fx.duotone,
                FxDuotone(
                    shadow: Renderer.straightLinear(RGBA.parse(d["shadows"]) ?? RGBA(0, 0, 0)),
                    highlight: Renderer.straightLinear(RGBA.parse(d["highlights"]) ?? RGBA(1, 1, 1))))
        }
        if let a = n.props["adjust"]?.object, !a.isEmpty {
            filter(
                fx.adjust,
                FxAdjust(
                    p0: SIMD4(
                        Float(a["brightness"]?.double ?? 0), Float(a["contrast"]?.double ?? 1),
                        Float(a["saturation"]?.double ?? 1), Float((a["hue"]?.double ?? 0) * .pi / 180)),
                    p1: SIMD4(Float(a["temperature"]?.double ?? 0), 0, 0, 0)))
        }
        if let blur, blur > 0 {
            let output = spare(for: layer)
            blurred(layer, radius: Float(blur) * scale, into: output)
            layer = output
        }
        return layer
    }

    private func drawBacking(_ effects: [String: JSONValue], behind layer: MTLTexture) {
        frame.renderer.clear(frame.cb, buffers.comp)
        let free = spare(for: layer)
        func tint(_ c: SIMD4<Float>, offset: SIMD4<Float> = .zero, blur: Float, intensity: Float = 1) {
            pass(fx.tint, [layer], into: free, FxTint(c: c, p: offset))
            if blur > 0.5 { blurred(free, radius: blur, into: free) }
            over(free, onto: buffers.comp, intensity: intensity)
        }
        if let d = effects["dropShadow"]?.object {
            let color = RGBA.parse(d["color"]) ?? RGBA(0, 0, 0)
            tint(
                color.linearPremultiplied(opacity: d["opacity"]?.double ?? 0.6),
                offset: SIMD4(
                    0, 0, Float(d["x"]?.double ?? 0) * scale * texel.x, Float(d["y"]?.double ?? 12) * scale * texel.y),
                blur: Float(d["blur"]?.double ?? 24) * scale)
        }
        if let g = effects["glow"]?.object {
            let color = RGBA.parse(g["color"]) ?? frame.renderer.foreground
            tint(
                color.linearPremultiplied(), blur: max(1, Float(g["radius"]?.double ?? 30) * scale),
                intensity: Float(g["intensity"]?.double ?? 1))
        }
        if let o = effects["outline"]?.object, let w = o["width"]?.double, w > 0 {
            outline(layer, width: Float(w) * scale, options: o)
        }
    }

    private func outline(_ layer: MTLTexture, width: Float, options: [String: JSONValue]) {
        guard var source = buffers.jfaA, var destination = buffers.jfaB else { return }
        pass(fx.jfaInit, [layer], into: source, SIMD4<Float>.zero)
        // A flood wider than the largest possible canvas diagonal covers the entire target.
        let extent = min(Float(SafeNumber.maxCanvas * 2), width)
        var step = 1
        while Float(step) <= extent.rounded(.up) { step <<= 1 }
        while step >= 1 {
            pass(fx.jfaStep, [source], into: destination, SIMD4(Float(step), 0, 0, 0))
            swap(&source, &destination)
            step >>= 1
        }
        let color = RGBA.parse(options["color"]) ?? RGBA(1, 1, 1)
        let tint = FxTint(
            c: color.linearPremultiplied(opacity: options["opacity"]?.double ?? 1), p: SIMD4(extent, 0, 0, 0))
        pass(fx.outline, [source], into: buffers.comp, tint, load: .load)
    }

    private func finish(_ n: EvalNode, opacity: Double, clipBase: MTLTexture?, mask: EvalNode?) {
        var result = buffers.comp
        if let g = n.props["grain"]?.object, let amount = g["amount"]?.double, amount > 0 {
            let u = FxGrain(p: SIMD4(Float(amount), Float(g["size"]?.double ?? 2), seed(g["rate"]?.double ?? 12), 0))
            pass(fx.grain, [result], into: buffers.b, u)
            result = buffers.b
        }
        if opacity != 1 {
            let output = result === buffers.b ? buffers.a : buffers.b
            pass(frame.renderer.scalePSO, [result], into: output, SIMD4(Float(opacity), 0, 0, 0))
            result = output
        }
        if let clipBase {
            pass(fx.mask, [result, clipBase], into: buffers.tmp, SIMD4<Float>.zero)
            result = buffers.tmp
        }
        if let mask, let spec = n.props["mask"]?.object {
            guard let maskTexture = buffers.maskTex else {
                frame.renderer.clear(frame.cb, buffers.comp)
                return
            }
            frame.drawIsolated(mask, into: maskTexture)
            let p = SIMD4<Float>(spec["mode"]?.string == "luma" ? 1 : 0, spec["invert"]?.bool == true ? 1 : 0, 0, 0)
            let output = result === buffers.tmp ? buffers.a : buffers.tmp
            pass(fx.mask, [result, maskTexture], into: output, p)
            result = output
        }
        if result !== buffers.comp { frame.renderer.blit(frame.cb, from: result, to: buffers.comp, region: region) }
    }

    private func blurred(_ layer: MTLTexture, radius: Float, into output: MTLTexture) {
        let sigma = max(radius / 2, 0.5)
        let factor = sigma >= 24 ? 4 : sigma >= 8 ? 2 : 1
        let width = (buffers.width + factor - 1) / factor
        let height = (buffers.height + factor - 1) / factor
        guard factor > 1, let (a, b) = fx.smallPair(device: frame.renderer.device, width: width, height: height) else {
            blurPasses(layer, via: buffers.tmp, into: output, sigma: sigma, area: region)
            return
        }
        let x = region.x / factor, y = region.y / factor
        let area = MTLScissorRect(
            x: x, y: y,
            width: min(width - x, region.width / factor + 2), height: min(height - y, region.height / factor + 2))
        let down = SIMD4<Float>(texel.x * Float(factor) / 4, texel.y * Float(factor) / 4, 0, 0)
        pass(fx.resample, [layer], into: a, down, scissor: area)
        blurPasses(a, via: b, into: a, sigma: sigma / Float(factor), area: area)
        pass(fx.resample, [a], into: output, SIMD4<Float>.zero)
    }

    private func blurPasses(
        _ source: MTLTexture, via temp: MTLTexture, into output: MTLTexture, sigma: Float, area: MTLScissorRect
    ) {
        let stride = max(1, sigma * 3 / 48)
        let h = SIMD4<Float>(1 / Float(source.width), 0, sigma, stride)
        let v = SIMD4<Float>(0, 1 / Float(source.height), sigma, stride)
        pass(fx.blur, [source], into: temp, h, scissor: area)
        pass(fx.blur, [temp], into: output, v, scissor: area)
    }
}
