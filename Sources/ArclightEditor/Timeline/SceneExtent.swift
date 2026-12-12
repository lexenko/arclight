import ArclightCore
import Foundation

enum SceneExtent {
    static func lastFrame(_ duration: Double, fps: Double) -> Double {
        max(0, ((duration * fps).rounded(.up) - 1) / fps)
    }

    static func latest(_ s: Scene) -> (key: Double, start: Double) {
        var key = 0.0, start = 0.0
        for n in s.nodes {
            let st = n.start ?? 0
            start = max(start, st)
            for p in n.props.values { if case .keys(let ks) = p, let last = ks.last { key = max(key, st + last.t) } }
        }
        return (key, start)
    }

    static func isPast(_ t: Double, _ duration: Double, fps: Double) -> Bool { t > duration + 0.5 / fps }

    static func grownDuration(before: Scene, after: Scene, fps: Double) -> Double? {
        let b = latest(before), a = latest(after)
        let wasOver = isPast(b.key, before.duration, fps: fps) || isPast(b.start, before.duration, fps: fps)
        guard !wasOver else { return nil }
        var d = after.duration
        if isPast(a.key, d, fps: fps) { d = (a.key * fps).rounded() / fps + 1 / fps }
        if isPast(a.start, d, fps: fps) { d = max(d, (a.start * fps).rounded() / fps + 1) }
        return d > after.duration + 1e-9 ? d : nil
    }
}
