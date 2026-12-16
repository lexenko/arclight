import CoreGraphics
import Foundation
import Metal
import simd

struct BezierCurve: Equatable {
    var p0: CGPoint
    var p1: CGPoint
    var p2: CGPoint
    var p3: CGPoint

    init(p0: CGPoint = .zero, p1: CGPoint, p2: CGPoint, p3: CGPoint) {
        self.p0 = p0; self.p1 = p1; self.p2 = p2; self.p3 = p3
    }

    func point(at t: CGFloat) -> CGPoint {
        let u = 1 - t
        let a = u * u * u, b = 3 * u * u * t, c = 3 * u * t * t, d = t * t * t
        return CGPoint(
            x: a * p0.x + b * p1.x + c * p2.x + d * p3.x,
            y: a * p0.y + b * p1.y + c * p2.y + d * p3.y)
    }

    var bounds: CGRect {
        var minX = min(p0.x, p3.x), maxX = max(p0.x, p3.x)
        var minY = min(p0.y, p3.y), maxY = max(p0.y, p3.y)
        for t in Self.extremeTs(p0.x, p1.x, p2.x, p3.x) {
            let p = point(at: t)
            minX = min(minX, p.x); maxX = max(maxX, p.x)
        }
        for t in Self.extremeTs(p0.y, p1.y, p2.y, p3.y) {
            let p = point(at: t)
            minY = min(minY, p.y); maxY = max(maxY, p.y)
        }
        return CGRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY)
    }

    var length: CGFloat {
        let pts = flattened()
        return zip(pts, pts.dropFirst()).reduce(0) { $0 + Self.dist($1.0, $1.1) }
    }

    func flattened(tolerance: CGFloat = 0.25) -> [CGPoint] {
        var out: [CGPoint] = [p0]
        Self.subdivide(p0, p1, p2, p3, tolerance: max(tolerance, 1e-3), depth: 0, out: &out)
        return out
    }

    func trimmed(from a: CGFloat, to b: CGFloat, tolerance: CGFloat = 0.25) -> [CGPoint] {
        let lo = min(max(a, 0), 1), hi = min(max(b, 0), 1)
        guard hi > lo else { return [] }
        let pts = flattened(tolerance: tolerance)
        guard pts.count >= 2 else { return [] }
        var cum: [CGFloat] = [0]
        for i in 1..<pts.count { cum.append(cum[i - 1] + Self.dist(pts[i - 1], pts[i])) }
        let total = cum[cum.count - 1]
        guard total > 0 else { return [] }
        let s = lo * total, e = hi * total
        var out: [CGPoint] = [Self.point(atLength: s, pts: pts, cum: cum)]
        for i in 1..<(pts.count - 1) where cum[i] > s && cum[i] < e { out.append(pts[i]) }
        let end = Self.point(atLength: e, pts: pts, cum: cum)
        if Self.dist(out[out.count - 1], end) > 1e-9 { out.append(end) }
        return out.count >= 2 ? out : []
    }

    private static func extremeTs(_ a0: CGFloat, _ a1: CGFloat, _ a2: CGFloat, _ a3: CGFloat) -> [CGFloat] {
        let a = a1 - a0, b = a2 - a1, c = a3 - a2
        let qa = a - 2 * b + c, qb = 2 * (b - a), qc = a
        var ts: [CGFloat] = []
        if abs(qa) < 1e-12 {
            if abs(qb) > 1e-12 { ts.append(-qc / qb) }
        } else {
            let disc = qb * qb - 4 * qa * qc
            if disc >= 0 {
                let s = sqrt(disc)
                ts.append((-qb + s) / (2 * qa))
                ts.append((-qb - s) / (2 * qa))
            }
        }
        return ts.filter { $0 > 0 && $0 < 1 }
    }

    private static func subdivide(
        _ a: CGPoint, _ b: CGPoint, _ c: CGPoint, _ d: CGPoint, tolerance: CGFloat, depth: Int, out: inout [CGPoint]
    ) {
        if depth >= 24 || flatEnough(a, b, c, d, tolerance: tolerance) { out.append(d); return }
        let ab = mid(a, b), bc = mid(b, c), cd = mid(c, d)
        let abc = mid(ab, bc), bcd = mid(bc, cd), m = mid(abc, bcd)
        subdivide(a, ab, abc, m, tolerance: tolerance, depth: depth + 1, out: &out)
        subdivide(m, bcd, cd, d, tolerance: tolerance, depth: depth + 1, out: &out)
    }

    private static func flatEnough(
        _ a: CGPoint, _ b: CGPoint, _ c: CGPoint, _ d: CGPoint, tolerance: CGFloat
    ) -> Bool {
        let dx = d.x - a.x, dy = d.y - a.y
        let len2 = dx * dx + dy * dy
        if len2 < 1e-12 { return dist(a, b) <= tolerance && dist(a, c) <= tolerance }
        let len = sqrt(len2)
        func off(_ p: CGPoint) -> CGFloat { abs((p.x - a.x) * dy - (p.y - a.y) * dx) / len }
        return off(b) <= tolerance && off(c) <= tolerance
    }

    private static func point(atLength s: CGFloat, pts: [CGPoint], cum: [CGFloat]) -> CGPoint {
        if s <= 0 { return pts[0] }
        if s >= cum[cum.count - 1] { return pts[pts.count - 1] }
        var i = 1
        while i < cum.count - 1, cum[i] < s { i += 1 }
        let seg = cum[i] - cum[i - 1]
        let u = seg > 0 ? (s - cum[i - 1]) / seg : 0
        return lerp(pts[i - 1], pts[i], u)
    }

    private static func mid(_ a: CGPoint, _ b: CGPoint) -> CGPoint {
        CGPoint(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2)
    }

    private static func dist(_ a: CGPoint, _ b: CGPoint) -> CGFloat { hypot(b.x - a.x, b.y - a.y) }

    private static func lerp(_ a: CGPoint, _ b: CGPoint, _ u: CGFloat) -> CGPoint {
        CGPoint(x: a.x + (b.x - a.x) * u, y: a.y + (b.y - a.y) * u)
    }
}

enum PathRaster {
    struct Entry {
        let texture: MTLTexture
        let rect: SIMD4<Float>
    }

    static let maxPixels: CGFloat = 4096

    static func stroke(
        _ path: CGPath, width: CGFloat, roundCap: Bool, pixelScale: Float, device: MTLDevice
    ) -> Entry? {
        let b = path.boundingBoxOfPath
        guard !b.isNull, width > 0, b.width > 0 || b.height > 0 else { return nil }
        let bo = b.insetBy(dx: -width / 2, dy: -width / 2)
        var q = CGFloat(pow(1.05, (log(max(Double(pixelScale), 0.02)) / log(1.05)).rounded()))
        q = min(q, maxPixels / max(bo.width, bo.height))
        let rasterH = max(1, (bo.height * q).rounded())
        q = rasterH / bo.height
        let pad: CGFloat = 2
        let w = Int(ceil(bo.width * q + pad * 2)), h = Int(ceil(bo.height * q + pad * 2))
        guard let ctx = CoverageMask.context(width: w, height: h) else { return nil }
        ctx.setStrokeColor(gray: 1, alpha: 1)
        ctx.translateBy(x: pad, y: pad)
        ctx.scaleBy(x: q, y: -q)
        ctx.translateBy(x: -bo.minX, y: -bo.maxY)
        ctx.addPath(path)
        ctx.setLineWidth(width)
        ctx.setLineCap(roundCap ? .round : .butt)
        ctx.setLineJoin(.round)
        ctx.strokePath()
        guard let tex = CoverageMask.texture(ctx, device: device) else { return nil }
        let rect = SIMD4<Float>(
            Float(bo.minX - pad / q), Float(bo.minY - pad / q), Float(CGFloat(w) / q), Float(CGFloat(h) / q))
        return Entry(texture: tex, rect: rect)
    }
}

final class BezierRasterCache {
    private static var caches: [ObjectIdentifier: BezierRasterCache] = [:]
    private static let lock = NSLock()

    static func shared(for device: MTLDevice) -> BezierRasterCache {
        lock.lock()
        defer { lock.unlock() }
        if let c = caches[ObjectIdentifier(device)] { return c }
        let c = BezierRasterCache(device: device)
        caches[ObjectIdentifier(device)] = c
        return c
    }

    let device: MTLDevice
    private var cachedBytes = 0
    private let rasterLock = NSLock()
    private var rasters: [String: PathRaster.Entry?] = [:]

    init(device: MTLDevice) { self.device = device }

    func get(
        curve: BezierCurve, strokeWidth: CGFloat, roundCap: Bool, trim: (CGFloat, CGFloat), pixelScale: Float
    ) -> PathRaster.Entry? {
        let a = (trim.0 * 1000).rounded() / 1000, b = (trim.1 * 1000).rounded() / 1000
        guard b > a, strokeWidth > 0 else { return nil }
        let q = pow(1.05, (log(max(Double(pixelScale), 0.02)) / log(1.05)).rounded())
        let key =
            "\(curve.p0.x),\(curve.p0.y),\(curve.p1.x),\(curve.p1.y),\(curve.p2.x),\(curve.p2.y),"
            + "\(curve.p3.x),\(curve.p3.y)|\(strokeWidth)|\(roundCap)|\(a)|\(b)|\(q)"
        rasterLock.lock()
        defer { rasterLock.unlock() }
        if let e = rasters[key] { return e }
        if rasters.count >= 256 {
            rasters.removeAll()
            cachedBytes = 0
        }
        let pts = curve.trimmed(from: a, to: b)
        guard pts.count >= 2 else { rasters[key] = .some(nil); return nil }
        let path = CGMutablePath()
        path.move(to: pts[0])
        for p in pts.dropFirst() { path.addLine(to: p) }
        let e = PathRaster.stroke(
            path, width: strokeWidth, roundCap: roundCap, pixelScale: pixelScale, device: device)
        let bytes = e?.texture.allocatedSize ?? 0
        let limit = 64 * 1024 * 1024
        guard bytes <= limit else { return e }
        if cachedBytes + bytes > limit {
            rasters.removeAll()
            cachedBytes = 0
        }
        cachedBytes += bytes
        rasters[key] = .some(e)
        return e
    }
}

extension Renderer {
    static func bezierCurve(_ n: EvalNode) -> BezierCurve {
        func vec(_ k: String, _ d: (Double, Double)) -> CGPoint {
            let a = n.props[k]?.doubles ?? [d.0, d.1]
            return CGPoint(x: a.first ?? d.0, y: a.count > 1 ? a[1] : d.1)
        }
        return BezierCurve(p1: vec("c1", (50, -50)), p2: vec("c2", (150, 50)), p3: vec("to", (200, 0)))
    }

    static func bezierTrim(_ n: EvalNode) -> (CGFloat, CGFloat) {
        let t = n.props["trim"]?.doubles ?? [0, 1]
        let a = min(max(t.first ?? 0, 0), 1), b = min(max(t.count > 1 ? t[1] : 1, 0), 1)
        return (CGFloat(a), CGFloat(b))
    }

    func drawBezier(_ n: EvalNode, mvp: simd_float4x4, pxScale: Float, enc: MTLRenderCommandEncoder) {
        let (a, b) = Self.bezierTrim(n)
        guard b > a else { return }
        let sw = CGFloat(n.num("strokeWidth", 4))
        guard sw > 0 else { return }
        guard
            let e = BezierRasterCache.shared(for: device).get(
                curve: Self.bezierCurve(n), strokeWidth: sw, roundCap: n.str("cap", "butt") == "round",
                trim: (a, b), pixelScale: pxScale)
        else { return }
        let fill = n.color("stroke") ?? n.color("fill") ?? foreground
        var u = TexU(
            mvp: mvp, unit: matrix_identity_float4x4, rect: e.rect,
            color: fill.linearPremultiplied(opacity: n.opacity), clip: TexU.noClip, mode: .zero)
        enc.setRenderPipelineState(texPipeline)
        drawTexturedQuad(&u, texture: e.texture, enc: enc)
    }

    static func bezierBounds(_ n: EvalNode) -> CGRect? {
        let (a, b) = Self.bezierTrim(n)
        guard b > a else { return nil }
        let pts = Self.bezierCurve(n).trimmed(from: a, to: b)
        guard let first = pts.first else { return nil }
        var minX = first.x, maxX = first.x, minY = first.y, maxY = first.y
        for p in pts.dropFirst() {
            minX = min(minX, p.x); maxX = max(maxX, p.x)
            minY = min(minY, p.y); maxY = max(maxY, p.y)
        }
        let sw = CGFloat(n.num("strokeWidth", 4))
        return CGRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY).insetBy(dx: -sw / 2, dy: -sw / 2)
    }
}
