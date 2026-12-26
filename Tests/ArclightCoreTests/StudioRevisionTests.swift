import Foundation
import Testing

@testable import ArclightCore
@testable import ArclightEditor

@MainActor @Suite(.serialized) struct StudioRevisionTests {
    @Test func multiLayerPreviewApplyAndUndo() throws {
        var scene = Scene(id: "shot", duration: 10)
        scene.nodes = ["a", "b", "c"].map { Node(id: $0, type: "shape") }
        scene.nodes[1].start = 3
        scene.nodes[0].end = 2
        let box = try TempProject(scenes: [scene])
        defer { box.remove() }
        let doc = try EditorDocument(url: box.url)
        let original = doc.scene
        doc.selection = "a"
        doc.multiSelection = ["b", "c"]
        doc.openMoment()
        doc.moment.excluded = ["c"]
        let selected = doc.momentScope().excluding(doc.moment.excluded)
        #expect(selected.editable.map(\.id) == ["a", "b"])
        #expect(selected.window == 0...10)
        doc.previewMoment("fadeIn", value: 1)
        let preview = try #require(doc.moment.proposal)
        #expect(preview.animation!.upperBound > 3)
        #expect(doc.scene == original)
        #expect(try box.store.scene("shot").nodes == original.nodes)
        doc.applyMoment()
        #expect(doc.scene.nodes[0] != original.nodes[0])
        #expect(doc.scene.nodes[1] != original.nodes[1])
        #expect(doc.scene.nodes[2] == original.nodes[2])
        doc.undoMoment()
        #expect(doc.scene.nodes == original.nodes)
    }

    @Test func overlappingClipsAndExplicitPicker() throws {
        var scene = Scene(id: "shot", duration: 5)
        scene.sounds = ["first", "second", "third", "music"].map { id in
            var ref = AudioRef(src: "tap.wav")
            ref.id = id
            if id == "first" { ref.phrase = SoundPhrase(voice: "sine", bpm: 120, notes: [[1, 60, -12]]) }
            ref.role = id == "music" ? "music" : "sfx"
            return ref
        }
        let box = try TempProject(scenes: [scene])
        defer { box.remove() }
        let samples = [Float](repeating: 0.1, count: Int(Stereo.rate))
        try SceneMix.write(Stereo(l: samples, r: samples), to: box.store.assetsURL.appendingPathComponent("tap.wav"))
        let doc = try EditorDocument(url: box.url)
        doc.setSoundStudioActive(true)
        let row = try #require(doc.soundStemLayout().row(for: .sfx))
        #expect(row.expanded && row.visiblePlacements.count == 2 && row.pageCount == 2)
        let first = try #require(row.placements.first { $0.ref.id == "first" })
        doc.cueStudioClip(first)
        #expect(doc.time == 0.5)
        #expect(first.clip.audibleStart == 0)
        doc.openMoment(clip: .sound(id: "first"))
        doc.chooseMomentClips()
        let scope = doc.momentScope()
        #expect(Set(scope.editable.map(\.id)) == ["first", "second", "third"])
        #expect(scope.excluding(doc.moment.excluded).editable.map(\.id) == ["first"])
        doc.moment.excluded.remove("third")
        #expect(scope.excluding(doc.moment.excluded).editable.count == 2)
        let req = MomentRequest(
            scope: scope.excluding(doc.moment.excluded), before: doc.scene,
            project: doc.project, time: 0, audioInputs: doc.momentAudioInputs())
        let proposal = try req.preview([.init(slot: 1, operation: "gainDB", value: -3)], source: "test")
        #expect(proposal.after.sound("first")?.phrase == doc.scene.sound("first")?.phrase)
        #expect(proposal.after.sound("first")?.gain != doc.scene.sound("first")?.gain)
        #expect(proposal.after.sound("music") == doc.scene.sound("music"))
        #expect(proposal.after.sound("second") == doc.scene.sound("second"))
        doc.soundStudio.expandedStems.remove(.sfx)
        doc.setSoundStudioActive(false)
        doc.setSoundStudioActive(true)
        #expect(doc.soundStemLayout().row(for: .sfx)?.showsOverview == true)
        doc.inspectStudioClip(row.placements[2])
        #expect(doc.soundStemLayout().row(for: .sfx)?.visiblePlacements.first?.key == row.placements[2].key)
    }

    @Test func progressOnlySummarizesSuccessfulWork() {
        let guide = ChatItem(kind: .tool, text: "", tool: "guide", input: #"{"topic":"world"}"#, ok: true)
        #expect(ChatToolNames.action(guide, live: true) == "Checking creative direction")
        let edit = ChatItem(kind: .tool, text: "", tool: "scene_apply", ok: true)
        let failure = ChatItem(kind: .tool, text: "", tool: "export", ok: false)
        #expect(ChatWorkGroup.milestones([guide, edit, failure, edit]) == [ChatToolNames.done("scene_apply")])
        #expect(ChatPrompt.studio.contains("inspect the pair"))
    }
}
