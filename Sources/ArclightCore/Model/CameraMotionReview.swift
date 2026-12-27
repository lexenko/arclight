import Foundation
import simd

/// A warning about the path, never an automatic edit. Probe a fixed point at
/// the subject plane on either side of each key. A continuous pan and a lens
/// change can cancel at the center, so check the edges as well.
package struct CameraMotionReview {
    package let first: Double
    package let second: Double

    package var note: String {
        let times = [first, second].map { Format.number($0.rounded(places: 3)) + "s" }.joined(separator: " and ")
        return
            "Camera speed changes abruptly at \(times). Check the move at playback speed. For a continuous shot, match the incoming and outgoing velocities of the position and target. Preserve deliberate cuts."
    }

    package static func inspect(_ scene: Scene, width: Double, height: Double, evaluator ev: Evaluator) -> Self? {
        guard case .keys(let keys)? = scene.camera, keys.count >= 4, width > 0, height > 0 else { return nil }
        let w = Float(width), h = Float(height)
        // A small, fixed time step estimates the one-sided derivative, independent of delivery fps.
        let step = 1.0 / 240
        var prior: Double?
        for i in 1..<(keys.count - 1) {
            let a = keys[i - 1], b = keys[i], c = keys[i + 1]
            guard b.t > 0, b.t < scene.duration, b.t - a.t > 0.12, c.t - b.t > 0.12,
                b.ease != .hold, c.ease != .hold,
                [a, b, c].allSatisfy({ $0.v["shake"] == nil && $0.v.object != nil })
            else {
                prior = nil
                continue
            }
            let segment = Prop.keys([a, b, c])
            func camera(_ time: Double) -> CameraState {
                let value = ev.sceneValue(segment, scene, T: time)
                return CameraState.make(value, width: w, height: h, time: time)
            }
            let current = camera(b.t), before = camera(b.t - step), after = camera(b.t + step)
            let distance = current.focus
            guard distance > current.near, distance.isFinite, current.focalPx > 0 else { continue }
            var jump: Float = 0
            for side: Float in [-1, 0, 1] {
                let plane = current.forward + current.right * (side * w * 0.32 / current.focalPx)
                let point = SIMD4<Float>(current.position + distance * plane, 1)
                func projected(_ state: CameraState) -> SIMD2<Float>? {
                    let p = state.viewProj * point
                    guard p.w > state.near else { return nil }
                    return SIMD2(p.x * (w / h), p.y) / (2 * p.w)
                }
                guard let x = projected(before), let y = projected(current), let z = projected(after) else { continue }
                let speedChange = simd_length((z - y) - (y - x)) / Float(step)
                if speedChange.isFinite { jump = max(jump, speedChange) }
            }
            // Two nearby corners are more informative than a single purposeful stop.
            // 0.18 picture heights per second is ~6.5 pixels per frame at 1080p30.
            guard jump > 0.18 else { continue }
            if let prior, b.t - prior <= 2 { return Self(first: prior, second: b.t) }
            prior = b.t
        }
        return nil
    }
}
