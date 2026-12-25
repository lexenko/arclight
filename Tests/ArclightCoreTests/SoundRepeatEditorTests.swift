import Testing

@testable import ArclightCore
@testable import ArclightEditor

@Suite struct SoundRepeatEditorTests {
    @Test @MainActor func repeatEditsUndoAndPersistForBothClipKinds() throws {
        var scene = Scene(id: "loops", duration: 8)
        var ref = AudioRef(src: "wind.wav")
        ref.offset = 1.5
        ref.trim = 0.2
        ref.length = 3
        scene.audio = ref
        ref.id = "wind"
        scene.sounds = [ref]
        let (doc, project) = try makeDoc(scene: scene)
        defer { project.remove() }

        let key = SoundClipKey.sound(id: "wind")
        doc.editSoundClip(key) { SoundRepeatMode.toEnd.apply(to: &$0, duration: scene.duration) }
        let repeated = try #require(doc.scene.sound("wind"))
        #expect(SoundRepeatMode(repeated) == .toEnd)
        #expect(repeated.length == nil)
        #expect(repeated.trim == 0.2)
        #expect(doc.scene.audio == scene.audio)
        doc.undo()
        #expect(doc.scene.sound("wind") == ref)
        doc.redo()
        doc.editSoundClip(key) { SoundRepeatMode.timed.apply(to: &$0, duration: scene.duration) }
        #expect(doc.scene.sound("wind")?.length == 6.5)
        doc.editSoundClip(.reference) {
            SoundRepeatMode.timed.apply(to: &$0, duration: scene.duration)
            $0.loopFade = 0.15
            $0.send = 0
        }
        #expect(doc.saveNow().succeeded)
        let saved = try ProjectStore(url: project.url).scene("loops")
        #expect(saved.duration == 8)
        #expect(saved.audio?.length == 3)
        #expect(saved.audio?.loop == true)
        #expect(saved.audio?.loopFade == 0.15)
        #expect(saved.audio?.send == 0)
        #expect(saved.sound("wind")?.length == 6.5)
        doc.editSoundClip(.reference) { SoundRepeatMode.once.apply(to: &$0, duration: scene.duration) }
        #expect(doc.scene.audio?.loop == nil)
        #expect(doc.scene.audio?.length == 3)
        #expect(doc.scene.audio?.send == 0)
    }
}
