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

extension Renderer {
    // Draws a stack of 2D layers (a whole overlay, or one group's precomposed subtree) into target.
    // `divisor` removes an ancestor group's baked opacity so a precomp can apply it once at composite time.
    func renderOverlay(
        _ stack: [EvalNode], into target: MTLTexture, world: MTLTexture, proj: simd_float4x4, scale: Double,
        assets: URL?, cb: MTLCommandBuffer, t: RenderTargets, divisor: Double, parentOf: [String: String?], depth: Int,
        container: FxKit.Targets? = nil
    ) {
        var ou = FrameU()
        func overlayPass(clear: Bool) -> MTLRenderCommandEncoder? {
            let enc = pass(cb, color: target, clear: clear ? .zero : nil, coc: t.coc, clearCoc: false)
            enc?.setFragmentSamplerState(sampler, index: 0)
            enc?.setFragmentBytes(&ou, length: MemoryLayout<FrameU>.stride, index: 1)
            return enc
        }
        let plan = OverlayStack(stack, parentOf: parentOf)
        // The clipping base belongs to this stack, independent of whether the layer
        // that supplied it was a leaf or a group. Nested stacks use their own base.
        let storage =
            plan.clipBases.isEmpty
            ? nil : container ?? (try? fx.targets(device: device, width: t.width, height: t.height))
        var currentBase: MTLTexture?
        var enc = overlayPass(clear: true)
        for n in plan.layers {
            guard let e = enc else { break }
            let id = n.node.id
            let group = Renderer.groupNeedsPrecomp(n)
            let isBase = plan.clipBases.contains(id)
            if n.props["clip"]?.bool != true { currentBase = nil }
            var m = n
            m.opacity = n.opacity / divisor
            if group || isBase || currentBase != nil || Renderer.needsEffects(m) {
                e.endEncoding()
                let x =
                    try? group
                    ? fx.groupTargets(device: device, width: t.width, height: t.height, depth: depth)
                    : fx.targets(device: device, width: t.width, height: t.height)
                if let x {
                    let mask = n.props["mask"]?["node"]?.string.flatMap { plan.byID[$0] }
                    if group {
                        drawGroupPrecomp(
                            n, descendants: plan.descendants[id] ?? [], x: x, into: target, world: world,
                            divisor: divisor,
                            clipBase: currentBase, maskNode: mask, depth: depth, proj: proj, scale: scale,
                            assets: assets, cb: cb, t: t, parentOf: parentOf)
                    } else {
                        drawWithEffects(
                            m, x: x, proj: proj, scale: scale, assets: assets, cb: cb, t: t, target: target,
                            world: world, clipBase: currentBase, maskNode: mask)
                    }
                    if isBase, let base = storage?.base {
                        blit(cb, from: x.comp, to: base)
                        currentBase = base
                    }
                }
                enc = overlayPass(clear: false)
                continue
            }
            let mvp = proj * m.world
            let px = Float(scale) * M.maxScale(m.world)
            if m.node.type == "text" && glyphsTouch(m, pxScale: px) {
                e.endEncoding()
                drawTextUnion(m, mvp: mvp, pxScale: px, cb: cb, t: t, target: target)
                enc = overlayPass(clear: false)
                continue
            }
            drawFlatLayer(m, mvp: mvp, px: px, assets: assets, enc: e)
        }
        enc?.endEncoding()
    }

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
