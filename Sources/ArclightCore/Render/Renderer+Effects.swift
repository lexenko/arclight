import Foundation
import Metal
import simd

extension Renderer {
    static func layerNeedsIsolation(_ n: EvalNode) -> Bool {
        if let b = n.props["blend"]?.string, b != "normal" { return true }
        if n.props["clip"]?.bool == true { return true }
        if n.props["mask"]?["node"]?.string != nil { return true }
        if let a = n.props["adjust"]?.object, !a.isEmpty { return true }
        if let e = n.props["effects"]?.object {
            if (e["blur"]?.double ?? 0) > 0 { return true }
            for k in ["outline", "dropShadow", "glow"] where e[k]?.object != nil { return true }
        }
        if n.props["key"]?.object != nil { return true }
        if n.props["duotone"]?.object != nil { return true }
        if (n.props["grain"]?["amount"]?.double ?? 0) > 0 { return true }
        if (n.props["boil"]?["amount"]?.double ?? 0) > 0 { return true }
        return false
    }

    static func needsEffects(_ n: EvalNode) -> Bool {
        guard Schema.effectTypes.contains(n.node.type) else { return false }
        return layerNeedsIsolation(n)
    }

    static func groupNeedsPrecomp(_ n: EvalNode) -> Bool {
        n.node.type == "group" && layerNeedsIsolation(n)
    }

    static func straightLinear(_ c: RGBA) -> SIMD4<Float> {
        SIMD4(Float(RGBA.toLinear(c.r)), Float(RGBA.toLinear(c.g)), Float(RGBA.toLinear(c.b)), Float(c.a))
    }

    static func maskIDs(_ overlay: [EvalNode]) -> Set<String> {
        Set(overlay.compactMap { $0.props["mask"]?["node"]?.string })
    }

    static func isUnder(_ n: EvalNode, ancestor: String, parentOf: [String: String?]) -> Bool {
        var cur = n.node.parent, hops = 0
        while let c = cur, hops < 64 {
            if c == ancestor { return true }
            cur = parentOf[c] ?? nil
            hops += 1
        }
        return false
    }

    func clear(_ cb: MTLCommandBuffer, _ tex: MTLTexture) {
        let rp = MTLRenderPassDescriptor()
        rp.colorAttachments[0].texture = tex
        rp.colorAttachments[0].loadAction = .clear
        rp.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
        rp.colorAttachments[0].storeAction = .store
        cb.makeRenderCommandEncoder(descriptor: rp)?.endEncoding()
    }

    func blit(_ cb: MTLCommandBuffer, from a: MTLTexture, to b: MTLTexture, region r: MTLScissorRect? = nil) {
        guard let e = cb.makeBlitCommandEncoder() else { return }
        if let r {
            e.copy(
                from: a, sourceSlice: 0, sourceLevel: 0, sourceOrigin: MTLOrigin(x: r.x, y: r.y, z: 0),
                sourceSize: MTLSize(width: r.width, height: r.height, depth: 1), to: b, destinationSlice: 0,
                destinationLevel: 0, destinationOrigin: MTLOrigin(x: r.x, y: r.y, z: 0))
        } else {
            e.copy(from: a, to: b)
        }
        e.endEncoding()
    }

    func effectRegion(_ n: EvalNode, scale: Double, width w: Int, height h: Int) -> MTLScissorRect {
        let full = MTLScissorRect(x: 0, y: 0, width: w, height: h)
        guard let b = localBounds(n), b.width.isFinite, b.height.isFinite else { return full }
        let bounds = M.transformRect(b, matrix: n.world)
        guard bounds.minX.isFinite, bounds.minY.isFinite, bounds.maxX.isFinite, bounds.maxY.isFinite else {
            return full
        }
        let e = n.props["effects"]?.object ?? [:]
        // Boil can displace the silhouette past the ordinary antialiasing margin.
        var m = max(0, n.props["boil"]?["amount"]?.double ?? 0)
        if let o = e["outline"]?.object { m += o["width"]?.double ?? 12 }
        if let d = e["dropShadow"]?.object {
            m += max(abs(d["x"]?.double ?? 0), abs(d["y"]?.double ?? 12)) + 2 * (d["blur"]?.double ?? 24)
        }
        if let g = e["glow"]?.object { m += 2 * (g["radius"]?.double ?? 30) }
        m += 2 * (e["blur"]?.double ?? 0)
        let pad = m * scale + 4
        // Clip in floating point before converting huge off-screen coordinates.
        func edge(_ point: Double, limit: Int) -> Int {
            Int(min(Double(limit), max(0, point)))
        }
        let x0 = edge((bounds.minX * scale - pad).rounded(.down), limit: w)
        let y0 = edge((bounds.minY * scale - pad).rounded(.down), limit: h)
        let x1 = edge((bounds.maxX * scale + pad).rounded(.up), limit: w)
        let y1 = edge((bounds.maxY * scale + pad).rounded(.up), limit: h)
        guard x1 > x0, y1 > y0 else { return MTLScissorRect(x: 0, y: 0, width: 1, height: 1) }
        return MTLScissorRect(x: x0, y: y0, width: x1 - x0, height: y1 - y0)
    }
}
