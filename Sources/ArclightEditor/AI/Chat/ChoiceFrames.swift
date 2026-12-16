import ArclightCore
import SwiftUI

final class ChoiceFrames: FrameQueue {
    private var scenes: [String: (scene: Scene?, read: Date)] = [:]

    init() { super.init(delay: 0.008, cap: 600, offMain: true) }

    static let loopFPS: Double = 15

    // A private renderer used only on FrameQueue.renderQueue. The document's renderer is
    // shared with the live Metal canvas, so preview jobs must never touch it off-main.
    private static let renderer: Renderer? = {
        let r = try? Renderer()
        r?.draft = true
        return r
    }()

    static func loopTimes(_ s: Scene) -> [Double] {
        let d = max(0.1, s.duration)
        let n = max(2, min(40, Int((d * loopFPS).rounded())))
        return (0..<n).map { Double($0) * d / Double(n) }
    }

    func scene(_ doc: EditorDocument, _ id: String) -> Scene? {
        if let c = scenes[id], Date().timeIntervalSince(c.read) < 1 { return c.scene }
        let url = doc.url.appendingPathComponent("scenes").appendingPathComponent("\(id).json")
        let s = JSONFile.read(Scene.self, from: url) ?? doc.store.scenes[id]
        let kept = s ?? scenes[id]?.scene
        scenes[id] = (kept, Date())
        return kept
    }

    static func key(_ s: Scene, _ t: Double, _ width: Double) -> String {
        "\(s.id):\(s.rev):\(Int((t * 1000).rounded())):\(Int(width))"
    }

    func image(_ doc: EditorDocument, _ s: Scene, _ t: Double, _ width: Double) -> CGImage? {
        let k = Self.key(s, t, width)
        if let img = images[k] { return img }
        let project = doc.project
        let assets = doc.assets
        enqueue(k) {
            guard let r = Self.renderer else { return nil }
            let (cw, _) = project.size(for: s)
            let scale = max(0.02, min(1, width / Double(cw)))
            return try? r.image(scene: s, project: project, assets: assets, time: t, scale: scale)
        }
        return nil
    }

    func isFailed(_ s: Scene, _ t: Double, _ width: Double) -> Bool {
        failed.contains(Self.key(s, t, width))
    }

    func retryFrame(_ s: Scene, _ t: Double, _ width: Double) {
        retry(Self.key(s, t, width))
    }
}
