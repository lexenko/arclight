import Foundation
import simd

public struct CameraState {
    public var viewProj: simd_float4x4
    public var position: SIMD3<Float>
    public var right: SIMD3<Float>
    public var up: SIMD3<Float>
    public var forward: SIMD3<Float>
    public var focalPx: Float
    public var near: Float
    public var far: Float = 100_000
    public var aspect: Float = 16 / 9
    var focus: Float
    var blur: Float
    var range: Float

    public static func make(_ json: JSONValue?, width w: Float, height h: Float, time T: Double = 0) -> CameraState {
        let o = json?.object ?? [:]
        func v3(_ k: String, _ d: SIMD3<Float>) -> SIMD3<Float> {
            guard let a = o[k]?.doubles, a.count >= 3 else { return d }
            return SIMD3(Float(a[0]), Float(a[1]), Float(a[2]))
        }
        let fov = Float(o["fov"]?.double ?? 40) * .pi / 180
        let t = tan(fov / 2)
        let defaultDist = (h / 2) / t
        let target = v3("target", SIMD3(w / 2, h / 2, 0))
        var eye = v3("position", SIMD3(w / 2, h / 2, -defaultDist))
        var shakeRoll: Float = 0
        let shakes = o["shake"].map { $0.array ?? [$0] } ?? []
        for s in shakes {
            guard let so = s.object, let at = so["at"]?.double else { continue }
            let k = T - at
            guard k > 0, k < (so["duration"]?.double ?? 0.6) else { continue }
            let d = exp(-k * (so["decay"]?.double ?? 9))
            let f = (so["freq"]?.double ?? 9) * 2 * .pi
            eye.y += Float((so["y"]?.double ?? 8) * d * sin(k * f))
            shakeRoll += Float((so["roll"]?.double ?? 0.35) * d * sin(k * f * 1.27))
        }
        var f = simd_normalize(target - eye)
        if !f.x.isFinite { f = SIMD3(0, 0, 1) }
        let roll = (Float(o["roll"]?.double ?? 0) + shakeRoll) * .pi / 180
        let near = Float(o["near"]?.double ?? 1), far = Float(o["far"]?.double ?? 100_000)
        let dof = o["dof"]?.object ?? [:]
        let focus = Float(dof["focus"]?.double ?? Double(simd_length(target - eye)))
        return perspective(
            eye: eye, forward: f, roll: roll, near: near, far: far, aspect: w / h, height: h, tangent: t,
            focus: focus, blur: Float(dof["blur"]?.double ?? 0), range: Float(dof["range"]?.double ?? 0.5))
    }

    static func perspective(
        eye: SIMD3<Float>, forward f: SIMD3<Float>, roll: Float, near: Float, far: Float,
        aspect: Float, height h: Float, tangent t: Float, focus: Float = 0, blur: Float = 0, range: Float = 0.5
    ) -> CameraState {
        var worldUp = SIMD3<Float>(0, -1, 0)
        if abs(simd_dot(f, worldUp)) > 0.999 { worldUp = SIMD3(0, 0, 1) }
        var r = simd_normalize(simd_cross(f, worldUp))
        var u = simd_cross(r, f)
        if roll != 0 {
            let r2 = r * cos(roll) + u * sin(roll)
            u = u * cos(roll) - r * sin(roll)
            r = r2
        }
        let view = simd_float4x4(rows: [
            SIMD4(r.x, r.y, r.z, -simd_dot(r, eye)),
            SIMD4(u.x, u.y, u.z, -simd_dot(u, eye)),
            SIMD4(f.x, f.y, f.z, -simd_dot(f, eye)),
            SIMD4(0, 0, 0, 1),
        ])
        let fy = 1 / t
        let proj = simd_float4x4(rows: [
            SIMD4(fy / aspect, 0, 0, 0),
            SIMD4(0, fy, 0, 0),
            SIMD4(0, 0, far / (far - near), -near * far / (far - near)),
            SIMD4(0, 0, 1, 0),
        ])
        return CameraState(
            viewProj: proj * view, position: eye, right: r, up: u, forward: f,
            focalPx: (h / 2) / t, near: near, far: far, aspect: aspect,
            focus: focus, blur: blur, range: range)
    }

    public func depth(_ p: SIMD3<Float>) -> Float { simd_dot(p - position, forward) }

    public func ray(at p: SIMD2<Float>, width w: Float, height h: Float) -> (origin: SIMD3<Float>, dir: SIMD3<Float>) {
        let d = forward + right * ((p.x - w / 2) / focalPx) + up * ((h / 2 - p.y) / focalPx)
        return (position, simd_normalize(d))
    }
}
