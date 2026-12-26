import Foundation
import Testing

@testable import ArclightCore
@testable import ArclightEditor

@MainActor @Suite(.serialized)
struct SoundClipResolutionTests {
    private func document() throws -> (EditorDocument, TempProject) {
        var scene = Scene(id: "keys", duration: 8)
        scene.audio = AudioRef(src: "voice.wav")
        var named = AudioRef(src: "score.wav")
        named.id = "score"
        named.role = "music"
        scene.sounds = [AudioRef(src: "score.wav"), named]
        return try makeDoc(scene: scene)
    }

    @Test func legacyPromotionIsOneUndoAndStaleKeysCannotEditOtherSources() throws {
        let (doc, project) = try document()
        defer { project.remove() }
        let key = SoundClipKey.legacy(index: 0, src: "score.wav")
        let before = doc.scene.sounds
        doc.selectSoundClip(key)
        #expect(doc.scene.sounds == before && !doc.canUndo)
        let promoted = try #require(doc.editSoundClip(key) { $0.offset = 2 })
        #expect(promoted.selectionId == doc.selectedSound)
        #expect(promoted != .sound(id: "score"))
        #expect(doc.soundRef(promoted)?.offset == 2)
        #expect(doc.soundRef(.sound(id: "score"))?.offset == nil)
        doc.undo()
        #expect(doc.scene.sounds == before && !doc.canUndo)
        let stale = SoundClipKey.legacy(index: 0, src: "different.wav")
        #expect(doc.soundRef(stale) == nil)
        #expect(doc.editSoundClip(stale) { $0.gain = 2 } == nil)
        #expect(doc.scene.sounds == before && !doc.canUndo)
    }

    @Test func selectionAndNudgeResolveTheCurrentRowOrReference() throws {
        let (doc, project) = try document()
        defer { project.remove() }
        doc.selectedSound = "score"
        #expect(doc.resolvedClip(for: doc.selectedSound)?.index == 1)
        doc.editSounds { $0.swapAt(0, 1) }
        #expect(doc.resolvedClip(for: doc.selectedSound)?.index == 0)
        #expect(doc.nudgeSound(6))
        #expect(doc.scene.sounds?[0].offset == 6 / doc.fps)
        #expect(doc.scene.sounds?[1].offset == nil)
        doc.selectSoundClip(.reference)
        #expect(doc.resolvedClip(for: doc.selectedSound)?.role == .voice)
        #expect(doc.nudgeSound(-1))
        #expect(doc.scene.audio?.offset == -1 / doc.fps)
        doc.selectedSound = "gone"
        #expect(!doc.nudgeSound(3))
        #expect(doc.resolvedClip(for: doc.selectedSound) == nil)
    }

    @Test func toolEditorAndSoloAgreeOnNeutralStemRemoval() throws {
        let (doc, project) = try document()
        defer { project.remove() }
        doc.setStemGain(.music, gain: 0.5)
        doc.toggleStemMute(.music)
        let muted = doc.scene
        let input = AudioPlayback.Input(muted, solo: "score", assets: doc.assets)
        #expect(input.scene.stemMix(for: .music) == SoundStemMix(gain: 0.5))
        #expect(muted.stemMix(for: .music) == SoundStemMix(gain: 0.5, mute: true))
        doc.setStemGain(.music, gain: 1)
        #expect(doc.scene.stemMix(for: .music) == SoundStemMix(mute: true))
        let solo = AudioPlayback.Input(doc.scene, solo: "score", assets: doc.assets)
        #expect(solo.scene.stemMix == nil)
        doc.toggleStemMute(.music)
        #expect(doc.scene.stemMix == nil)
        let cleared = try SceneOps.apply(
            [["op": "stem_mix", "role": "music", "gain": 1, "mute": false]], to: muted)
        #expect(cleared.scene.stemMix == nil)
        var copy = muted
        #expect(throws: ModelError.self) {
            try copy.editStemMix(.music) {
                $0.gain = 3
                throw ModelError.invalid("invalid mute")
            }
        }
        #expect(copy == muted)
    }
}
