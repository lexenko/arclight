import ArclightCore
import QuartzCore

extension EditorDocument {

    var tlZoom: Double { fitSpan() / tlVisible }

    static let timelineLimit: Double = 6 * 3600

    var lastFrameTime: Double { SceneExtent.lastFrame(scene.duration, fps: fps) }
    var viewTime: Double { min(time, lastFrameTime) }
    var isPastEnd: Bool { time > lastFrameTime + 0.5 / fps }

    var contentEnd: Double {
        var e = scene.duration
        for n in scene.nodes {
            let st = n.start ?? 0
            if let o = n.end { e = max(e, o) }
            for p in n.props.values { if case .keys(let ks) = p, let last = ks.last { e = max(e, st + last.t) } }
        }
        return e
    }

    func fitSpan() -> Double {
        if soundStudio.active && soundStudio.savedMotionView != nil { return max(1 / fps, scene.duration * 1.045) }
        let e = contentEnd
        return e + max(2, e * 0.055)
    }

    var panLimit: Double { Self.timelineLimit }

    var maxTime: Double { Self.timelineLimit }

    var maxVisible: Double { min(max(fitSpan() * 4, 60), panLimit) }

    func zoomTimeline(by f: Double, anchor: Double? = nil) {
        let a = anchor ?? time
        let minVisible = 12 / fps
        let v = min(max(tlVisible / f, minVisible), maxVisible)
        let frac = (a - tlOffset) / tlVisible
        tlVisible = v
        setTimelineOffset(a - frac * v)
    }

    func setTimelineOffset(_ o: Double) {
        tlOffset = min(max(0, o), max(0, panLimit - tlVisible))
    }

    func zoomToFit(animated: Bool = true) {
        let v = fitSpan()
        zoomTween?.invalidate(); zoomTween = nil
        guard animated, !Motion.reduce, !playing, abs(v - tlVisible) + tlOffset > 1e-6 else {
            tlVisible = v; tlOffset = 0; return
        }
        let v0 = tlVisible, o0 = tlOffset, start = CACurrentMediaTime(), dur = 0.22
        zoomTween = Timer.scheduledTimer(withTimeInterval: 1.0 / 60, repeats: true) { [weak self] t in
            guard let self else { t.invalidate(); return }
            let k = min(1, (CACurrentMediaTime() - start) / dur), e = 1 - pow(1 - k, 3)
            self.tlVisible = v0 + (v - v0) * e
            self.tlOffset = o0 * (1 - e)
            if k >= 1 { t.invalidate(); self.zoomTween = nil }
        }
    }

    func setDuration(_ d: Double) {
        let v = max(1 / fps, (d * fps).rounded() / fps)
        edit(grow: false) { $0.duration = v }
    }

    func followPlayhead() {
        if time < tlOffset || time > tlOffset + tlVisible { setTimelineOffset(time - tlVisible * 0.1) }
    }

    func keyTimes(node id: String?, prop: String? = nil, includeEdges: Bool = false) -> [Double] {
        var ts = Set<Double>()
        for n in scene.nodes where id == nil || n.id == id {
            let st = n.start ?? 0
            if includeEdges { ts.insert(st); if let e = n.end { ts.insert(e) } }
            for (k, p) in n.props where prop == nil || k == prop {
                if case .keys(let ks) = p { for kf in ks { ts.insert(((st + kf.t) * 1000).rounded() / 1000) } }
            }
        }
        if includeEdges { ts.insert(0); ts.insert(scene.duration); for m in scene.markers ?? [] { ts.insert(m.t) } }
        return ts.sorted()
    }

    func jumpKey(forward: Bool, node id: String?, prop: String? = nil) {
        let ts = keyTimes(node: id, prop: prop, includeEdges: prop == nil)
        let eps = 0.5 / fps
        let target = forward ? ts.first { $0 > time + eps } : ts.last { $0 < time - eps }
        if let t = target { playing = false; time = clampedTime(t); followPlayhead() }
    }

    func clearAnimation(_ id: String, _ prop: String) {
        guard let n = scene.node(id), let p = n.props[prop] else { return }
        let v = renderer.evaluator.value(p, t: time - (n.start ?? 0), T: time, duration: scene.duration)
        setRaw(id, prop, .value(v))
    }

    func clearAllAnimation(_ id: String) {
        guard let n = scene.node(id) else { return }
        edit { s in
            guard let i = s.nodes.firstIndex(where: { $0.id == id }) else { return }
            for (k, p) in n.props where p.isAnimated {
                if case .keys = p {
                    s.nodes[i].props[k] = .value(
                        renderer.evaluator.value(p, t: time - (n.start ?? 0), T: time, duration: s.duration))
                }
            }
        }
    }

    func snapTime(_ t: Double, tolerance: Double, exclude: Set<Double> = []) -> Double {
        var r = (t * fps).rounded() / fps
        guard snapping else { return r }
        let candidates = [time] + keyTimes(node: nil, includeEdges: true) + (scene.markers ?? []).map(\.t)
        if let best = candidates.filter({ !exclude.contains($0) }).min(by: { abs($0 - t) < abs($1 - t) }),
            abs(best - t) < tolerance
        {
            r = best
        }
        return r
    }
}
