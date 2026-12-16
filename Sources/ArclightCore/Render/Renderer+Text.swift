import CoreGraphics
import Foundation
import Metal
import simd

extension Renderer {
    func layout(_ n: EvalNode) -> TextLayout {
        let input = TextLayoutInput(n, evaluator: evaluator)
        if let cached = layouts[input] { return cached }
        if layouts.count >= 512 { layouts.removeAll() }
        let layout = input.layout()
        layouts[input] = layout
        return layout
    }

    struct GlyphQuad {
        var u: TexU
        let texture: MTLTexture
        let unitAlpha: Double
    }

    func textColor(_ n: EvalNode) -> RGBA { n.color("color") ?? n.color("fill") ?? foreground }

    func drawText(_ n: EvalNode, mvp: simd_float4x4, pxScale: Float, enc: MTLRenderCommandEncoder) {
        enc.setRenderPipelineState(texPipeline)
        for var q in glyphQuads(n, mvp: mvp, pxScale: pxScale) {
            drawTexturedQuad(&q.u, texture: q.texture, enc: enc)
        }
    }

    func glyphsTouch(_ n: EvalNode, pxScale: Float) -> Bool {
        let l = layout(n)
        let nodeTracking = CGFloat(n.num("tracking", 0))
        let tracking = l.runs.map { $0.tracking ?? nodeTracking }.min() ?? nodeTracking
        guard tracking < 0, l.runs.allSatisfy({ $0.color == nil }) else { return false }
        return l.minInkGap < 0.5 / CGFloat(max(pxScale, 1e-6))
    }

    func drawTextUnion(
        _ n: EvalNode, mvp: simd_float4x4, pxScale: Float, cb: MTLCommandBuffer, t: RenderTargets,
        target: MTLTexture
    ) {
        let quads = glyphQuads(n, mvp: mvp, pxScale: pxScale)
        guard !quads.isEmpty else { return }
        let rp = MTLRenderPassDescriptor()
        rp.colorAttachments[0].texture = t.cover
        rp.colorAttachments[0].loadAction = .clear
        rp.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
        rp.colorAttachments[0].storeAction = .store
        guard let enc = cb.makeRenderCommandEncoder(descriptor: rp) else { return }
        enc.setRenderPipelineState(coverPSO)
        enc.setFragmentSamplerState(sampler, index: 0)
        for var q in quads {
            q.u.color = SIMD4(0, 0, 0, Float(q.unitAlpha))
            drawTexturedQuad(&q.u, texture: q.texture, enc: enc)
        }
        enc.endEncoding()
        var c = textColor(n).linearPremultiplied(opacity: n.opacity)
        fullscreen(cb, target: target, pso: unionPSO, textures: [t.cover], params: &c, loadAction: .load)
    }

    func glyphQuads(_ n: EvalNode, mvp: simd_float4x4, pxScale: Float) -> [GlyphQuad] {
        let l = layout(n)
        guard !l.glyphs.isEmpty else { return [] }
        let size = n.num("size", 100)
        let nodeColor = textColor(n)

        let rv = n.props["reveal"]?.object
        let mode = rv?["by"]?.string ?? "char"
        let stagger = rv?["stagger"]?.double ?? 0.03, dur = max(rv?["duration"]?.double ?? 0.6, 1e-3)
        let delay = rv?["delay"]?.double ?? 0
        let ease = (try? rv?["ease"].map(Easing.init(json:))) ?? Easing("outExpo")
        let from = rv?["from"]?.object ?? ["opacity": 0, "y": .number(size * 0.4)]
        let mask = rv?["mask"]?.bool ?? false
        let order = rv?["order"]?.string ?? "forward"
        let count = l.unitCount[mode] ?? 1
        let big: Float = 1e7

        var out: [GlyphQuad] = []
        for g in l.glyphs {
            guard let e = glyphs.get(font: g.font, glyph: g.glyph, pixelScale: CGFloat(pxScale)) else { continue }
            var unitM = matrix_identity_float4x4
            var unitAlpha = 1.0
            if rv != nil {
                let idx = l.unit(g, mode)
                let k: Double
                switch order {
                case "reverse": k = Double(count - 1 - idx)
                case "center": k = abs(Double(idx) - Double(count - 1) / 2)
                case "random": k = floor(InstanceLayout.rand(Double(idx)) * Double(count))
                default: k = Double(idx)
                }
                let p = ease.apply((n.t - delay - k * stagger) / dur)
                let q = 1 - p
                func fv(_ key: String, _ d: Double) -> Double { from[key]?.double ?? d }
                unitAlpha = fv("opacity", 1) + (1 - fv("opacity", 1)) * p
                let c = l.unitCenter[mode]?[idx] ?? CGPoint(x: g.x, y: g.baseline)
                let s = Float(fv("scale", 1) + (1 - fv("scale", 1)) * p)
                var shear = matrix_identity_float4x4
                shear.columns.1.x = -tan(Float(fv("skew", 0) * q) * .pi / 180)
                unitM =
                    M.translate(Float(fv("x", 0) * q) + Float(c.x), Float(fv("y", 0) * q) + Float(c.y), 0)
                    * M.rotateZ(Float(fv("rotation", 0) * q) * .pi / 180)
                    * shear
                    * M.scale(s, s, 1)
                    * M.translate(-Float(c.x), -Float(c.y), 0)
            }
            let alpha = n.opacity * unitAlpha
            guard alpha > 0.0001 else { continue }
            let color = l.runs.isEmpty ? nodeColor : l.runs[g.run].color ?? nodeColor
            let rect = SIMD4<Float>(
                Float(g.x + e.ox / e.scale), Float(g.baseline - (e.oy + CGFloat(e.h)) / e.scale),
                Float(CGFloat(e.w) / e.scale), Float(CGFloat(e.h) / e.scale))
            let line = l.lines[g.line]
            let clip = mask ? SIMD4<Float>(-big, Float(line.top), big, Float(line.bottom)) : TexU.noClip
            let u = TexU(
                mvp: mvp, unit: unitM, rect: rect, color: color.linearPremultiplied(opacity: alpha), clip: clip,
                mode: .zero)
            out.append(GlyphQuad(u: u, texture: e.texture, unitAlpha: unitAlpha))
        }
        return out
    }
}
