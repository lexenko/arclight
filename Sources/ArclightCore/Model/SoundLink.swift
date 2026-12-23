import Foundation

extension Scene {
    /// A link preserves the editor's lead/lag, including offsets before zero.
    /// The saved offset stays absolute so earlier clients can still play it.
    public mutating func followLayerEdits(from before: Scene) {
        guard var clips = sounds, clips.contains(where: { $0.follow != nil }), nodes != before.nodes else { return }
        for i in clips.indices {
            guard let target = clips[i].follow else { continue }
            guard let layer = node(target) else { clips[i].follow = nil; continue }
            guard let id = clips[i].id, let old = before.sound(id), old.follow == target,
                old.offset == clips[i].offset, let original = before.node(target)
            else { continue }
            let delta = (layer.start ?? 0) - (original.start ?? 0)
            if delta != 0 { clips[i].offset = (old.offset ?? 0) + delta }
        }
        sounds = clips
    }
}
