import ArclightCore
import SwiftUI

final class ChoiceFrames: FrameQueue {
    private var scenes: [String: (scene: Scene?, read: Date)] = [:]

    init() { super.init(delay: 0.015, cap: 600) }

    static let loopFPS: Double = 12

    static func loopTimes(_ s: Scene) -> [Double] {
        let d = max(0.1, s.duration)
        let n = max(2, min(36, Int((d * loopFPS).rounded())))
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

    func image(_ doc: EditorDocument, _ s: Scene, _ t: Double, _ width: Double) -> CGImage? {
        let k = "\(s.id):\(s.rev):\(Int((t * 1000).rounded())):\(Int(width))"
        if let img = images[k] { return img }
        enqueue(k) { [weak doc] in doc?.preview(s, time: t, width: width) }
        return nil
    }
}
