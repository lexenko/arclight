import Foundation
import Testing

@testable import ArclightCore
@testable import ArclightEditor

@MainActor @Suite(.serialized) struct EditorFocusTests {
    private func arrangement() -> Scene {
        var scene = Scene(id: "scene", duration: 8)
        scene.sounds = (1...8).map { n in
            var ref = AudioRef(src: "sample.wav")
            ref.id = "part-\(n)"
            ref.role = n <= 4 ? "music" : "sfx"
            return ref
        }
        return scene
    }

    @Test func largeArrangementsKeepEveryPartAvailableWithoutExpandingTheTimeline() throws {
        let box = try TempProject(scenes: [arrangement()])
        defer { box.remove() }
        let doc = try EditorDocument(url: box.url)
        let before = doc.scene
        doc.setSoundStudioActive(true)
        let layout = doc.soundStemLayout()
        #expect(doc.soundTrackCount == 8)
        #expect(layout.rows.map(\.role) == doc.mixRoles)
        #expect(layout.rows.allSatisfy { $0.showsOverview })
        #expect(layout.rows.flatMap(\.placements).count == doc.soundTrackCount)
        let key = SoundClipKey.sound(id: "part-7")
        let clip = try #require(layout.placement(for: key))
        #expect(SoundPartAction(clip) == nil)
        doc.inspectStudioClip(clip)
        #expect(doc.soundStudio.expandedStems == [.sfx])
        #expect(doc.soundStudio.revealClip == key)
        #expect(doc.soundStudio.inspectorTab == .clip)
        doc.setSoundStudioActive(false)
        doc.setSoundStudioActive(true)
        #expect(doc.soundStudio.expandedStems == [.sfx])
        #expect(doc.scene == before)
    }

    @Test func existingSelectionAndReferenceAreVisibleOnEntry() throws {
        var scene = arrangement()
        scene.audio = AudioRef(src: "talk.wav")
        let box = try TempProject(scenes: [scene])
        defer { box.remove() }
        let doc = try EditorDocument(url: box.url)
        doc.selectSoundClip(.reference)
        doc.setSoundStudioActive(true)
        #expect(doc.soundTrackCount == 9)
        #expect(doc.soundStudio.revealClip == .reference)
        #expect(doc.soundStudio.expandedStems == [.voice])
        #expect(doc.soundStemLayout().row(for: .voice)?.visiblePlacements.first?.key == .reference)
        doc.soundStudio.expandedStems.removeAll()
        doc.setSoundStudioActive(false)
        doc.setSoundStudioActive(true)
        #expect(doc.soundStudio.expandedStems.isEmpty)
    }

    @Test func emptyMixExposesConfiguredGroupsAndNewImportsAppearInContext() throws {
        let box = try TempProject(scenes: [Scene(id: "scene", duration: 8)])
        defer { box.remove() }
        let doc = try EditorDocument(url: box.url)
        doc.setSoundStudioActive(true)
        #expect(doc.mixRoles.isEmpty)
        #expect(doc.soundStemLayout().rows.isEmpty)
        doc.soundStudio.showEmptyStems = true
        #expect(doc.mixRoles == SoundStemRole.ordered)
        #expect(doc.soundStemLayout().rows.map(\.role) == SoundStemRole.ordered)
        doc.soundStudio.showEmptyStems = false
        doc.setStemGain(.music, gain: 0.7)
        #expect(doc.mixRoles == [.music])
        let samples = [Float](repeating: 0, count: Int(Stereo.rate))
        try SceneMix.write(Stereo(l: samples, r: samples), to: box.store.assetsURL.appendingPathComponent("sample.wav"))
        doc.time = 1.5
        doc.addSound("sample.wav", role: .sfx)
        let selected = try #require(doc.soundClipKey(forSelection: doc.selectedSound))
        #expect(doc.soundStudio.revealClip == selected)
        #expect(doc.soundStudio.expandedStems == [.sfx])
        #expect(doc.soundRef(selected)?.offset == 1.5)
        #expect(doc.mixRoles == [.music, .sfx])
    }
}
