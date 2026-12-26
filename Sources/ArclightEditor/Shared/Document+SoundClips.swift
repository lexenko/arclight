import ArclightCore
import Foundation

/// Stable session identity for a sound clip in Sound Studio, including the scene's reference audio
/// and legacy extra clips that may lack an ID or share a duplicate ID.
enum SoundClipKey: Hashable, Sendable {
    case reference
    case sound(id: String)
    case legacy(index: Int, src: String)

    var selectionId: String? {
        switch self {
        case .reference: return EditorDocument.sceneAudioId
        case .sound(let id): return id
        case .legacy: return nil
        }
    }

    var stableSortKey: String {
        switch self {
        case .reference: return "0:@audio"
        case .sound(let id): return "1:\(id)"
        case .legacy(let index, let src): return "2:\(index):\(src)"
        }
    }
}

/// Resolve the key against the current scene, never a remembered row number.
/// Only legacy clips use the index, and only while the source still matches.
struct ResolvedSoundClip {
    let key: SoundClipKey
    let ref: AudioRef
    let index: Int?

    var isReference: Bool { key == .reference }
    var role: SoundStemRole { SoundStemRole.resolve(ref.role, isReference: isReference) }

    init?(_ key: SoundClipKey, in scene: Scene) {
        self.key = key
        switch key {
        case .reference:
            guard let audio = scene.audio else { return nil }
            ref = audio
            index = nil
        case .sound(let id):
            guard let list = scene.sounds, let i = list.firstIndex(where: { $0.id == id }) else { return nil }
            ref = list[i]
            index = i
        case .legacy(let i, let src):
            guard let list = scene.sounds, list.indices.contains(i), list[i].src == src else { return nil }
            ref = list[i]
            index = i
        }
    }

    init?(selection id: String, in scene: Scene) {
        self.init(id == EditorDocument.sceneAudioId ? .reference : .sound(id: id), in: scene)
    }
}

extension EditorDocument {
    func resolvedClip(for id: String?) -> ResolvedSoundClip? {
        id.flatMap { ResolvedSoundClip(selection: $0, in: scene) }
    }

    func soundClipKey(forSelection id: String?) -> SoundClipKey? { resolvedClip(for: id)?.key }

    func soundRef(_ key: SoundClipKey) -> AudioRef? { ResolvedSoundClip(key, in: scene)?.ref }

    func selectSoundClip(_ key: SoundClipKey?) {
        guard let key else {
            selectedSound = nil
            return
        }
        selection = nil
        multiSelection = []
        guard let source = ResolvedSoundClip(key, in: scene) else { return }
        if let id = key.selectionId {
            selectedSound = id
        } else if let id = source.ref.id, !id.isEmpty {
            selectedSound = id
        }
    }

    /// Promote legacy clips only on edit. The ID and the requested edit belong
    /// to the same undo record, so undo can restore an unnamed clip.
    @discardableResult
    func editSoundClip(
        _ key: SoundClipKey, grow: Bool = false, _ mutate: (inout AudioRef) -> Void
    ) -> SoundClipKey? {
        guard let source = ResolvedSoundClip(key, in: scene) else { return nil }
        let promotion: String?
        if case .legacy = key {
            promotion = SceneOps.uniqueSoundId(source.ref.src, in: scene.sounds ?? [])
        } else {
            promotion = nil
        }
        edit(grow: grow) { scene in
            var ref = source.ref
            if let promotion { ref.id = promotion }
            mutate(&ref)
            if let index = source.index { scene.sounds?[index] = ref } else { scene.audio = ref }
        }
        if let promotion {
            selectedSound = promotion
            return .sound(id: promotion)
        }
        return key
    }

    func assignSoundRole(_ key: SoundClipKey, role: SoundStemRole) {
        let updated = editSoundClip(key, grow: false) { ref in
            ref.role = role.rawValue
        }
        if let updated {
            soundStudio.expandedStems.insert(role)
            soundStudio.revealClip = updated
            soundStudio.focusedStem = role
        }
    }
}
