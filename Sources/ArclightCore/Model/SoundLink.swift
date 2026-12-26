import Foundation

extension Scene {
    /// A link preserves the editor's lead/lag, including offsets before zero.
    /// The saved offset stays absolute so earlier clients can still play it.
    public mutating func followLayerEdits(from before: Scene) {
        followLayerEdits(from: before, onUnknownTarget: { _ in })
    }

    /// An explicit batch rejects a never-existing target even when the layers didn't change.
    /// Deleting a previously valid layer simply unlinks its clips.
    mutating func followLayerEdits(from before: Scene, onUnknownTarget: (String) throws -> Void) rethrows {
        guard var clips = sounds, clips.contains(where: { $0.follow != nil }) else { return }
        let edited = nodes != before.nodes
        let layers = nodes.byID
        let originals = edited ? before.nodes.byID : layers
        var oldClips: [String: AudioRef] = [:]
        if edited {
            for ref in before.sounds ?? [] {
                if let id = ref.id, oldClips[id] == nil { oldClips[id] = ref }
            }
        }
        for i in clips.indices {
            guard let target = clips[i].follow else { continue }
            guard let layer = layers[target] else {
                if originals[target] == nil { try onUnknownTarget(target) }
                if edited { clips[i].follow = nil }
                continue
            }
            guard edited, let id = clips[i].id, let old = oldClips[id], old.follow == target,
                old.offset == clips[i].offset, let original = originals[target]
            else { continue }
            let delta = (layer.start ?? 0) - (original.start ?? 0)
            if delta != 0 { clips[i].offset = (old.offset ?? 0) + delta }
        }
        if edited { sounds = clips }
    }
}
