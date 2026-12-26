import Foundation
import Metal
import simd

/// A precomposed group occupies one slot in the containing stack. Keep the original
/// scene order, including when a child precedes its parent in the node array.
struct OverlayStack {
    let layers: [EvalNode]
    let descendants: [String: [EvalNode]]
    let clipBases: Set<String>
    let byID: [String: EvalNode]

    init(_ nodes: [EvalNode], parentOf: [String: String?]) {
        let groups = Set(nodes.lazy.filter(Renderer.groupNeedsPrecomp).map { $0.node.id })
        var children: [String: [EvalNode]] = [:]
        var direct: [EvalNode] = []
        for layer in nodes {
            var owner: String?
            if !groups.isEmpty {
                var parent = layer.node.parent
                for _ in 0..<64 {
                    guard let id = parent else { break }
                    if groups.contains(id) { owner = id }
                    parent = parentOf[id] ?? nil
                }
            }
            if let owner {
                children[owner, default: []].append(layer)
            } else {
                direct.append(layer)
            }
        }
        byID = Dictionary(nodes.lazy.map { ($0.node.id, $0) }, uniquingKeysWith: { first, _ in first })
        descendants = children
        let masks = Renderer.maskIDs(nodes)
        layers = direct.filter { !masks.contains($0.node.id) }
        var bases = Set<String>(), lastBase: String?
        for n in layers {
            if n.props["clip"]?.bool == true {
                if let lastBase { bases.insert(lastBase) }
            } else {
                lastBase = n.node.id
            }
        }
        clipBases = bases
    }
}

/// Scene geometry and Metal resources stay fixed while descending through groups.
struct OverlayFrame {
    let renderer: Renderer
    let proj: simd_float4x4
    let scale: Double
    let assets: URL?
    let cb: MTLCommandBuffer
    let t: RenderTargets
    let parentOf: [String: String?]

    func draw(
        _ stack: [EvalNode], into target: MTLTexture, world: MTLTexture, divisor: Double = 1, depth: Int = 0,
        container: FxKit.Targets? = nil
    ) {
        let fx = renderer.fx
        var ou = FrameU()
        func overlayPass(clear: Bool) -> MTLRenderCommandEncoder? {
            let enc = renderer.pass(cb, color: target, clear: clear ? .zero : nil, coc: t.coc, clearCoc: false)
            enc?.setFragmentSamplerState(renderer.sampler, index: 0)
            enc?.setFragmentBytes(&ou, length: MemoryLayout<FrameU>.stride, index: 1)
            return enc
        }
        let plan = OverlayStack(stack, parentOf: parentOf)
        // The clipping base belongs to this stack, independent of whether the layer
        // that supplied it was a leaf or a group. Nested stacks use their own base.
        let storage =
            plan.clipBases.isEmpty
            ? nil : container ?? (try? fx.targets(device: renderer.device, width: t.width, height: t.height))
        var currentBase: MTLTexture?
        var expectsBase = false
        var enc = overlayPass(clear: true)
        for n in plan.layers {
            guard let e = enc else { break }
            let id = n.node.id
            let group = Renderer.groupNeedsPrecomp(n)
            let isBase = plan.clipBases.contains(id)
            if n.props["clip"]?.bool != true {
                currentBase = nil
                expectsBase = isBase
            } else if expectsBase && currentBase == nil {
                // Never expose an unclipped layer when its base couldn't be rendered.
                continue
            }
            var m = n
            m.opacity = n.opacity / divisor
            if group || isBase || currentBase != nil || Renderer.needsEffects(m) {
                e.endEncoding()
                if let x = try? fx.targets(
                    device: renderer.device, width: t.width, height: t.height, groupDepth: group ? depth : nil)
                {
                    let mask = n.props["mask"]?["node"]?.string.flatMap { plan.byID[$0] }
                    let region: MTLScissorRect
                    if group {
                        // Children carry their ancestor's opacity. Remove it here and apply it once to the group.
                        draw(
                            plan.descendants[id] ?? [], into: x.layer, world: renderer.zeroTexture, divisor: n.opacity,
                            depth: depth + 1, container: x)
                        region = MTLScissorRect(x: 0, y: 0, width: t.width, height: t.height)
                    } else {
                        drawIsolated(m, into: x.layer)
                        region = renderer.effectRegion(m, scale: scale, width: t.width, height: t.height)
                    }
                    LayerCompositor(frame: self, buffers: x, region: region).compose(
                        m, opacity: group ? m.opacity : 1, clipBase: currentBase, mask: mask, target: target,
                        world: world)
                    if isBase, let base = storage?.base {
                        renderer.blit(cb, from: x.comp, to: base)
                        currentBase = base
                    }
                }
                enc = overlayPass(clear: false)
                continue
            }
            let mvp = proj * m.world
            let px = Float(scale) * M.maxScale(m.world)
            if m.node.type == "text" && renderer.glyphsTouch(m, pxScale: px) {
                e.endEncoding()
                renderer.drawTextUnion(m, mvp: mvp, pxScale: px, cb: cb, t: t, target: target)
                enc = overlayPass(clear: false)
                continue
            }
            renderer.drawFlatLayer(m, mvp: mvp, px: px, assets: assets, enc: e)
        }
        enc?.endEncoding()
    }

    func drawIsolated(_ n: EvalNode, into target: MTLTexture) {
        let mvp = proj * n.world
        let px = Float(scale) * M.maxScale(n.world)
        var fu = FrameU()
        guard let e = renderer.pass(cb, color: target, clear: .zero, coc: t.coc, clearCoc: false) else { return }
        e.setFragmentSamplerState(renderer.sampler, index: 0)
        e.setFragmentBytes(&fu, length: MemoryLayout<FrameU>.stride, index: 1)
        if n.node.type == "text" && renderer.glyphsTouch(n, pxScale: px) {
            e.endEncoding()
            renderer.drawTextUnion(n, mvp: mvp, pxScale: px, cb: cb, t: t, target: target)
            return
        }
        renderer.drawFlatLayer(n, mvp: mvp, px: px, assets: assets, enc: e)
        e.endEncoding()
    }
}

extension Renderer {
    func drawFlatLayer(_ n: EvalNode, mvp: simd_float4x4, px: Float, assets: URL?, enc e: MTLRenderCommandEncoder) {
        switch n.node.type {
        case "shape": drawShape(n, mvp: mvp, pxScale: px, enc: e)
        case "text": drawText(n, mvp: mvp, pxScale: px, enc: e)
        case "image": drawImage(n, mvp: mvp, assets: assets, enc: e)
        case "symbol": drawSymbol(n, mvp: mvp, pxScale: px, assets: assets, enc: e)
        default: break
        }
    }
}
