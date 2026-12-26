import Foundation
import Testing

@testable import ArclightCore
@testable import ArclightEditor

@MainActor @Suite(.serialized) struct SoundRestoreTests {
    @Test func restoreAndUndoSurviveSavingAcrossRevisions() throws {
        var s = Scene(id: "shot", duration: 4)
        var ref = AudioRef(src: "tone.wav")
        ref.id = "score"
        ref.role = "music"
        s.sounds = [ref]
        let project = try TempProject(scenes: [s])
        defer { project.remove() }
        try tone(project.store.assetsURL.appendingPathComponent(ref.src), seconds: 1)
        let doc = try EditorDocument(url: project.url)
        doc.setSoundStudioActive(true)
        doc.captureSoundBaseline()
        defer { doc.endSoundComparison() }
        doc.edit(grow: false) { $0.nodes = [Node(id: "new-title", type: "text")] }
        let picture = doc.scene.nodes
        doc.toggleStemMute(.music)
        #expect(doc.saveNow().succeeded)
        let b = try ProjectStore(url: project.url).scene("shot")
        #expect(b.stemMix?["music"]?.isMuted == true)

        #expect(doc.restoreSoundBaseline())
        #expect(doc.saveNow().succeeded)
        let restored = try ProjectStore(url: project.url).scene("shot")
        #expect(restored.rev > b.rev)
        #expect(restored.stemMix == nil && restored.sounds == b.sounds && restored.nodes == picture)
        doc.undo()
        #expect(doc.saveNow().succeeded)
        let recovered = try ProjectStore(url: project.url).scene("shot")
        #expect(recovered.rev > restored.rev)
        #expect(recovered.stemMix == b.stemMix && recovered.sounds == b.sounds && recovered.nodes == picture)
    }

    @Test func restoresOnlySoundAndRebuildsCurrentSideInOneUndoStep() throws {
        var a = Scene(id: "take", duration: 5)
        var clip = AudioRef(src: "tone.wav")
        clip.id = "dup"
        clip.minimumIntensity = .full
        clip.offset = 4
        a.sounds = [clip, clip, AudioRef(src: clip.src)]
        a.audio = AudioRef(src: clip.src)
        a.soundIntensity = .sparse
        a.loudness = -17
        a.stemMix = ["music": SoundStemMix(gain: 0.4)]
        a.room = RoomSpace(preset: .cathedral)
        let box = try TempProject(scenes: [a])
        defer { box.remove() }
        let doc = try EditorDocument(url: box.url)
        try tone(doc.assets.appendingPathComponent(clip.src), seconds: 1)
        doc.captureSoundBaseline(label: "First")
        defer { doc.endSoundComparison() }
        let comparison = doc.soundStudio.comparison
        let original = doc.scene
        doc.edit(grow: false) {
            $0.duration = 2
            $0.nodes = [Node(id: "title", type: "text")]
            $0.name = "New picture"
            $0.markers = [Marker(name: "Beat", t: 1)]
            $0.fps = 24
            $0.draft = true
        }
        #expect(!doc.canRestoreSoundBaseline)
        let expected = doc.scene
        doc.edit(grow: false) {
            $0.audio = nil
            $0.sounds = [clip]
            $0.soundIntensity = nil
            $0.loudness = nil
            $0.stemMix = nil
            $0.room = nil
        }
        let b = doc.scene
        let count = doc.undoStack.count
        comparison.candidateScene = b
        comparison.candidateLabel = "Old B"
        doc.setSoundCompareSide(.a)
        doc.toggleClipSolo("dup")
        doc.workArea = 0...1
        doc.setSoundRange(frames: 6, endExclusive: 24)
        doc.time = 0.5
        doc.playing = true
        #expect(doc.soundChangeSummary.contains("3 → 1"))
        #expect(doc.canRestoreSoundBaseline)
        #expect(doc.restoreSoundBaseline())
        #expect(doc.scene == expected)
        #expect(doc.time == 0.5 && doc.workArea == 0...1)
        #expect(!doc.playing && doc.selectedSound == nil && doc.soloSound == nil)
        #expect(comparison.baselineScene == original && comparison.baselineLabel == "First")
        #expect(comparison.side == .b && comparison.active && comparison.preparing)
        #expect(comparison.candidateScene == nil && comparison.candidateLabel == nil)
        #expect(comparison.window == 0.25...1)
        #expect(!doc.restoreSoundBaseline())
        #expect(doc.undoStack.count == count + 1)
        doc.undo()
        #expect(doc.scene == b)
        doc.redo()
        #expect(doc.scene == expected)
    }

    @Test func silenceClearsReferenceSelectionAndRetargetDropsA() throws {
        let box = try TempProject(scenes: [Scene(id: "first"), Scene(id: "next")])
        defer { box.remove() }
        let doc = try EditorDocument(url: box.url)
        doc.captureSoundBaseline()
        doc.edit(grow: false) { $0.audio = AudioRef(src: "later.wav") }
        doc.toggleClipSolo(EditorDocument.sceneAudioId)
        #expect(doc.restoreSoundBaseline())
        #expect(doc.scene.audio == nil && doc.selectedSound == nil && doc.soloSound == nil)
        let a = doc.scene
        doc.switchTo(try box.store.scene("next"))
        #expect(!doc.soundStudio.comparison.hasBaseline)
        doc.soundStudio.comparison.baselineScene = a
        doc.setSoundIntensity(.balanced)
        #expect(!doc.restoreSoundBaseline())
        #expect(doc.scene.soundIntensity == .balanced)
    }

    @Test func unavailableSourcesIncludeReferenceAndExcludedClips() throws {
        let box = try TempProject(scenes: [Scene(id: "take")])
        defer { box.remove() }
        let doc = try EditorDocument(url: box.url)
        var a = doc.scene
        var clip = AudioRef(src: "gone.wav")
        clip.minimumIntensity = .full
        a.soundIntensity = .sparse
        for reference in [true, false] {
            a.audio = reference ? clip : nil
            a.sounds = reference ? nil : [clip]
            doc.soundStudio.comparison.baselineScene = a
            #expect(doc.soundRestoreDisabledReason?.contains(clip.src) == true)
            #expect(!doc.restoreSoundBaseline())
            #expect(!doc.canUndo)
        }
    }

    @Test func sameCountEditKeepsUniqueSelectionAndRequiresFollowTarget() throws {
        var scene = Scene(id: "take", nodes: [Node(id: "title", type: "text")])
        var clip = AudioRef(src: "tone.wav")
        clip.id = "hit"
        clip.follow = "title"
        scene.sounds = [clip]
        let box = try TempProject(scenes: [scene])
        defer { box.remove() }
        let doc = try EditorDocument(url: box.url)
        try tone(doc.assets.appendingPathComponent(clip.src), seconds: 1)
        doc.captureSoundBaseline()
        defer { doc.endSoundComparison() }
        doc.edit(grow: false) { $0.sounds?[0].gain = 0.5 }
        doc.selectedSound = "hit"
        #expect(doc.soundChangeSummary == "Clips edited")
        doc.edit(grow: false) { $0.nodes = [] }
        #expect(!doc.restoreSoundBaseline())
        doc.undo()
        #expect(doc.restoreSoundBaseline())
        #expect(doc.selectedSound == "hit")
        #expect(doc.scene.sounds == [clip])
    }

    @Test func refusesInFlightEditsAndUnpolledWrites() throws {
        let box = try TempProject(scenes: [Scene(id: "take")])
        defer { box.remove() }
        let doc = try EditorDocument(url: box.url)
        doc.captureSoundBaseline()
        defer { doc.endSoundComparison() }
        doc.setSoundIntensity(.balanced)
        doc.beginGesture()
        #expect(!doc.restoreSoundBaseline())
        doc.endGesture()
        doc.busy = "Editing"
        #expect(!doc.canRestoreSoundBaseline)
        doc.busy = nil
        let b = doc.scene
        var other = b
        other.name = "External"
        try ProjectStore(url: box.url).save(scene: other)
        #expect(!doc.restoreSoundBaseline())
        #expect(doc.scene == b)
        #expect(doc.undoStack.count == 1)
        #expect(try ProjectStore(url: box.url).scene(b.id).name == other.name)
    }
}
