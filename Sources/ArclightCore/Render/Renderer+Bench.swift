import Foundation
import Metal
import QuartzCore

public struct BenchResult: Sendable {
    public var frames: Int
    public var cpuMean: Double, cpuP95: Double
    public var totalMean: Double, totalP95: Double
}

extension Renderer {
    public func bench(
        scene: Scene, project: Project, assets: URL?, frames: Int, fps: Double, scale: Double = 1
    ) throws -> (first: Double, result: BenchResult) {
        let (cw, ch) = project.size(for: scene)
        guard scale.isFinite else { throw RenderError.setup("non-finite benchmark scale") }
        let (w, h) = Renderer.pixelSize(width: cw, height: ch, scale: scale, rounding: .towardZero)
        let t = try makeTargets(width: w, height: h)
        guard let out = RenderTargets.texture(device, Renderer.outFormat, width: w, height: h) else {
            throw RenderError.readback
        }
        let saved = draft
        draft = true
        defer { draft = saved }
        var cpu: [Double] = [], total: [Double] = []
        var first = 0.0
        for i in 0...max(frames, 1) {
            guard let cb = queue.makeCommandBuffer() else { throw RenderError.readback }
            let t0 = CACurrentMediaTime()
            encode(
                scene: scene, project: project, assets: assets, time: Double(i) / fps, scale: Double(w) / Double(cw),
                transparent: false, commandBuffer: cb, targets: t, output: out)
            let t1 = CACurrentMediaTime()
            cb.commit()
            cb.waitUntilCompleted()
            let t2 = CACurrentMediaTime()
            if i == 0 { first = (t2 - t0) * 1000; continue }
            cpu.append((t1 - t0) * 1000); total.append((t2 - t0) * 1000)
        }
        func mean(_ a: [Double]) -> Double { a.isEmpty ? 0 : a.reduce(0, +) / Double(a.count) }
        func p95(_ a: [Double]) -> Double {
            let s = a.sorted()
            return s.isEmpty ? 0 : s[min(s.count - 1, Int(Double(s.count) * 0.95))]
        }
        return (
            first,
            BenchResult(
                frames: cpu.count, cpuMean: mean(cpu), cpuP95: p95(cpu), totalMean: mean(total), totalP95: p95(total))
        )
    }
}
