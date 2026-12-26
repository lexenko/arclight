import ArclightCore
import CoreGraphics
import Foundation

extension EditorDocument {
    func reveal(scene sceneId: String?, layer: String?, time t: Double? = nil) {
        if let sceneId, sceneId != scene.id {
            guard open(sceneOrArtboard: sceneId) else { flash("\(sceneId) no longer exists"); return }
        }
        if let layer {
            if scene.node(layer) != nil {
                selection = layer; multiSelection = []
            } else {
                flash("\(layer) is no longer in this scene")
            }
        }
        if let t { playing = false; time = min(max(0, t), maxTime) }
    }

    func layerExists(_ id: String, in sceneId: String?) -> Bool {
        guard let sceneId, sceneId != scene.id else { return scene.node(id) != nil }
        return WorkspaceContent(id: sceneId, in: store)?.scene.node(id) != nil
    }

    func restore(scene sceneId: String?, rev: Int) {
        if let sceneId, sceneId != scene.id {
            guard open(sceneOrArtboard: sceneId) else { flash("\(sceneId) no longer exists"); return }
        }
        restore(rev: rev)
    }

    func preview(_ s: Scene, time t: Double, width: Double) -> CGImage? {
        let saved = (renderer.only, renderer.draft)
        renderer.only = nil; renderer.draft = true
        defer { renderer.only = saved.0; renderer.draft = saved.1 }
        let (cw, _) = project.size(for: s)
        let scale = max(0.02, min(1, width / Double(cw)))
        return try? renderer.image(scene: s, project: project, assets: assets, time: t, scale: scale)
    }
}
