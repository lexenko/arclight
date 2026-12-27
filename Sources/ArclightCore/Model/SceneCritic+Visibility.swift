import Foundation
import simd

extension SceneCritic {
    static func checkFrustumVisibility(
        _ scene: Scene, samples: [(Double, [EvalNode])], cameras: [(Double, CameraState)],
        rendered: [Double], evaluator ev: Evaluator, width: Float, height: Float
    ) -> [SceneIssue] {
        var seen = Set<String>()
        var present = Set<String>()
        var everPresent: [(Node, Double)] = []
        func inspect(_ nodes: [EvalNode], at T: Double, camera cam: CameraState) {
            for n in nodes where (n.node.type == "box" && !n.bool("inside", false)) || n.node.type == "model" {
                guard !seen.contains(n.node.id), let b = nodeAABB(n) else { continue }
                if present.insert(n.node.id).inserted { everPresent.append((n.node, T)) }
                if isVisibleInCamera(b, cam: cam) { seen.insert(n.node.id) }
            }
        }
        for ((T, nodes), (_, cam)) in zip(samples, cameras) { inspect(nodes, at: T, camera: cam) }
        guard !present.isEmpty else { return [] }
        var times = Set(samples.map { $0.0 })
        // A travelling shot can pass a small object between two sparse scene samples.
        // Include the actual review frames, one at a time to bound memory on large scenes.
        for t in rendered.prefix(48) where t.isFinite && t >= 0 && t <= scene.duration && times.insert(t).inserted {
            let nodes = ev.evaluate(scene, T: t)
            let cam = CameraState.make(ev.sceneValue(scene.camera, scene, T: t), width: width, height: height, time: t)
            inspect(nodes, at: t, camera: cam)
        }
        func fixed(_ prop: Prop) -> Bool { if case .value = prop { return true }; return false }
        let still = scene.camera.map { fixed($0) && $0.json["shake"] == nil } ?? true
        var issues: [SceneIssue] = [], uncertain: [String] = []
        for (node, time) in everPresent where !seen.contains(node.id) {
            if still && node.parent == nil && node.props.values.allSatisfy(fixed) {
                issues.append(
                    SceneIssue(
                        severity: .error, category: .space, node: node.id, time: time,
                        message: "outside the camera frame — check camera position/target or object x,y,z"))
            } else {
                uncertain.append(node.id)
            }
        }
        if !uncertain.isEmpty {
            let ids = uncertain.prefix(4).joined(separator: ", ") + (uncertain.count > 4 ? ", …" : "")
            issues.append(
                SceneIssue(
                    severity: .warning, category: .space,
                    message:
                        "3D layers outside the sampled camera views (\(uncertain.count)): \(ids). They may enter between samples. Check the intended shot before changing the set."
                ))
        }
        return issues
    }

    private static func isVisibleInCamera(_ b: AABB3D, cam: CameraState) -> Bool {
        let corners = [
            SIMD3(b.min.x, b.min.y, b.min.z), SIMD3(b.max.x, b.min.y, b.min.z),
            SIMD3(b.min.x, b.max.y, b.min.z), SIMD3(b.max.x, b.max.y, b.min.z),
            SIMD3(b.min.x, b.min.y, b.max.z), SIMD3(b.max.x, b.min.y, b.max.z),
            SIMD3(b.min.x, b.max.y, b.max.z), SIMD3(b.max.x, b.max.y, b.max.z),
        ]
        var hasFront = false, hasBehind = false
        var loX: Float = .greatestFiniteMagnitude, hiX: Float = -.greatestFiniteMagnitude
        var loY: Float = .greatestFiniteMagnitude, hiY: Float = -.greatestFiniteMagnitude
        for c in corners {
            let clip = cam.viewProj * SIMD4(c, 1)
            if clip.w > 0.01 {
                hasFront = true
                let nx = clip.x / clip.w, ny = clip.y / clip.w
                loX = min(loX, nx); hiX = max(hiX, nx)
                loY = min(loY, ny); hiY = max(hiY, ny)
            } else {
                hasBehind = true
            }
        }
        guard hasFront else { return false }
        if hasBehind { return true }
        return hiX >= -1.08 && loX <= 1.08 && hiY >= -1.08 && loY <= 1.08
    }
}
