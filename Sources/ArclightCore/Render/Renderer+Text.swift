import CoreGraphics
import Foundation
import Metal
import simd

extension Renderer {
    func layout(_ n: EvalNode) -> TextLayout {
        TextLayoutInput(n, evaluator: evaluator).applyingMotion(shape: cachedLayout)
    }

    private func cachedLayout(_ input: TextLayoutInput) -> TextLayout {
        if let cached = layouts[input] { return cached }
        if layouts.count >= 512 { layouts.removeAll() }
        let layout = input.shaped()
        layouts[input] = layout
        return layout
    }

    struct GlyphQuad {
        var u: TexU
        let texture: MTLTexture
        let unitAlpha: Double
    }

    struct GlyphBatch {
        let baseline: TextBaseline?
        var quads: [GlyphQuad] = []
    }

    func textColor(_ n: EvalNode) -> RGBA { n.color("color") ?? n.color("fill") ?? foreground }

    func drawText(_ n: EvalNode, mvp: simd_float4x4, pxScale: Float, enc: MTLRenderCommandEncoder) {
        drawGlyphs(glyphQuads(n, mvp: mvp, pxScale: pxScale), cover: false, enc: enc)
    }

    private var curvePipeline: MTLRenderPipelineState {
        switch worldStage {
        case .off: return curvePSO
        case .color, .blended: return curveWorldPSO
        case .depth: return curveDepthPSO
        case .shadow: return curveShadowPSO
        }
    }

    private func drawGlyphs(_ batch: GlyphBatch, cover: Bool, enc: MTLRenderCommandEncoder) {
        if let path = batch.baseline {
            enc.setRenderPipelineState(cover ? curveCoverPSO : curvePipeline)
            path.samples.withUnsafeBytes { enc.setVertexBytes($0.baseAddress!, length: $0.count, index: 1) }
            var parameters = path.parameters
            enc.setVertexBytes(&parameters, length: MemoryLayout<SIMD4<Float>>.stride, index: 2)
        } else {
            enc.setRenderPipelineState(cover ? coverPSO : texPipeline)
        }
        for var q in batch.quads {
            if cover { q.u.color = SIMD4(0, 0, 0, Float(q.unitAlpha)) }
            if batch.baseline == nil {
                drawTexturedQuad(&q.u, texture: q.texture, enc: enc)
                continue
            }
            let vertices = max(1, Int(q.u.mode.y * q.u.mode.z)) * 6
            enc.setVertexBytes(&q.u, length: MemoryLayout<TexU>.stride, index: 0)
            enc.setFragmentBytes(&q.u, length: MemoryLayout<TexU>.stride, index: 0)
            enc.setFragmentTexture(q.texture, index: 0)
            enc.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: vertices)
        }
    }

    func glyphsTouch(_ n: EvalNode, pxScale: Float) -> Bool {
        let l = layout(n)
        let nodeTracking = CGFloat(n.num("tracking", 0))
        let tracking = l.runs.map { $0.tracking ?? nodeTracking }.min() ?? nodeTracking
        guard tracking < 0, l.runs.allSatisfy({ $0.color == nil }), !l.glyphs.contains(where: { $0.accent != nil })
        else { return false }
        return l.minInkGap < 0.5 / CGFloat(max(pxScale, 1e-6))
    }

    func drawTextUnion(
        _ n: EvalNode, mvp: simd_float4x4, pxScale: Float, cb: MTLCommandBuffer, t: RenderTargets,
        target: MTLTexture
    ) {
        let batch = glyphQuads(n, mvp: mvp, pxScale: pxScale)
        guard !batch.quads.isEmpty else { return }
        let rp = MTLRenderPassDescriptor()
        rp.colorAttachments[0].texture = t.cover
        rp.colorAttachments[0].loadAction = .clear
        rp.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
        rp.colorAttachments[0].storeAction = .store
        guard let enc = cb.makeRenderCommandEncoder(descriptor: rp) else { return }
        enc.setFragmentSamplerState(sampler, index: 0)
        drawGlyphs(batch, cover: true, enc: enc)
        enc.endEncoding()
        var c = n.maskTint(textColor(n), opacity: n.opacity)
        fullscreen(cb, target: target, pso: unionPSO, textures: [t.cover], params: &c, loadAction: .load)
    }

    func glyphQuads(_ n: EvalNode, mvp: simd_float4x4, pxScale: Float) -> GlyphBatch {
        let l = layout(n)
        var batch = GlyphBatch(baseline: TextBaseline(n, layout: l))
        guard !l.glyphs.isEmpty else { return batch }
        let nodeColor = textColor(n)
        let limit: CGFloat = batch.baseline == nil && worldStage != .shadow ? .infinity : 4096
        l.forEachPlacedGlyph(n) { g, unitM, unitAlpha, clip in
            guard let e = glyphs.get(font: g.font, glyph: g.glyph, pixelScale: CGFloat(pxScale), rasterLimit: limit)
            else { return }
            let alpha = n.opacity * unitAlpha
            var color = l.runs.isEmpty ? nodeColor : l.runs[g.run].color ?? nodeColor
            if let (tint, weight) = g.accent {
                color.r += (tint.r - color.r) * weight
                color.g += (tint.g - color.g) * weight
                color.b += (tint.b - color.b) * weight
            }
            let rect = SIMD4<Float>(
                Float(g.x + e.ox / e.scale), Float(g.baseline - (e.oy + CGFloat(e.h)) / e.scale),
                Float(CGFloat(e.w) / e.scale), Float(CGFloat(e.h) / e.scale))
            var u = TexU(
                mvp: mvp, unit: unitM, rect: rect, color: n.maskTint(color, opacity: alpha), clip: clip,
                mode: .zero)
            if let path = batch.baseline {
                if path.bend {
                    // Subdivide both axes so a rotated reveal still follows the curve.
                    u.mode.y = min(96, max(1, ceil(rect.z * pxScale / 5)))
                    u.mode.z = min(64, max(1, ceil(rect.w * pxScale / 10)))
                } else {
                    u.mode.w = l.pivotX(g, unit: unitM)
                }
            }
            batch.quads.append(GlyphQuad(u: u, texture: e.texture, unitAlpha: unitAlpha))
        }
        return batch
    }
}

extension TextLayout {
    func pivotX(_ g: Glyph, unit: simd_float4x4) -> Float {
        let center = SIMD4(Float(g.x + g.advance / 2), Float(g.baseline - capHeight / 2), 0, 1)
        return (unit * center).x
    }

    // Share the exact reveal transform and line clip with curved type's ink bounds.
    func forEachPlacedGlyph(
        _ n: EvalNode, _ visit: (Glyph, simd_float4x4, Double, SIMD4<Float>) -> Void
    ) {
        let size = n.num("size", 100)
        let rv = n.props["reveal"]?.object
        let mode = rv?["by"]?.string ?? "char"
        let stagger = rv?["stagger"]?.double ?? 0.03, dur = max(rv?["duration"]?.double ?? 0.6, 1e-3)
        let delay = rv?["delay"]?.double ?? 0
        let ease = (try? rv?["ease"].map(Easing.init(json:))) ?? Easing("outExpo")
        let from = rv?["from"]?.object ?? ["opacity": 0, "y": .number(size * 0.4)]
        let mask = rv?["mask"]?.bool ?? false
        let order = rv?["order"]?.string ?? "forward"
        let count = unitCount[mode] ?? 1
        let big: Float = 1e7

        for g in glyphs {
            var unitM = matrix_identity_float4x4
            var unitAlpha = 1.0
            if rv != nil {
                let idx = unit(g, mode)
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
                let c = unitCenter[mode]?[idx] ?? CGPoint(x: g.x, y: g.baseline)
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
            unitAlpha *= g.opacity
            guard n.opacity * unitAlpha > 0.0001 else { continue }
            let line = lines[g.line]
            let clip = mask ? SIMD4<Float>(-big, Float(line.top), big, Float(line.bottom)) : TexU.noClip
            visit(g, unitM, unitAlpha, clip)
        }
    }
}
