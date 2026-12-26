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
        #expect(row.expanded && row.visiblePlacements.count == 3)
        #expect(doc.soundStemLayout().rows.map(\.role) == [.music, .sfx])
        doc.soundStudio.showEmptyStems = true
        #expect(doc.soundStemLayout().rows.map(\.role) == SoundStemRole.ordered)
        doc.soundStudio.showEmptyStems = false
        let first = try #require(row.placements.first { $0.ref.id == "first" })
        doc.cueStudioClip(first)
        #expect(doc.time == 0.5)
        #expect(first.clip.audibleStart == 0)
        doc.openMoment(clip: .sound(id: "first"))
        doc.beginMomentSelection()
        let all = doc.availableMomentTargets(role: .sfx)
        #expect(Set(all.editable.map(\.id)) == ["first", "second", "third"])
        #expect(doc.moment.choosing == [MomentScope.Key(id: "first", role: .sfx)])
        doc.moment.choosing?.insert(.init(id: "third", role: .sfx))
        doc.confirmMomentSelection()
        let scope = doc.momentScope()
        #expect(Set(scope.editable.map(\.id)) == ["first", "third"])
        let req = MomentRequest(
            scope: scope, before: doc.scene,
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
        #expect(doc.soundStemLayout().row(for: .sfx)?.visiblePlacements.last?.key == row.placements[2].key)
    }

    @Test func progressOnlySummarizesSuccessfulWork() {
        let guide = ChatItem(kind: .tool, text: "", tool: "guide", input: #"{"topic":"world"}"#, ok: true)
        #expect(ChatToolNames.action(guide, live: true) == "Checking creative direction")
        let edit = ChatItem(kind: .tool, text: "", tool: "scene_apply", ok: true)
        let failure = ChatItem(kind: .tool, text: "", tool: "export", ok: false)
        #expect(ChatWorkGroup.milestones([guide, edit, failure, edit]) == [ChatToolNames.done("scene_apply")])
        #expect(ChatPrompt.studio.contains("inspect the pair"))
    }

    @Test func progressReportsRealOutcomesWithElidedPlansAndWithoutClaimingListening() {
        let pic = ChatItem(
            kind: .tool, text: "saved study rev 1 (19 nodes, 3.5s)\n details", tool: "scene_create",
            input: "<elided 17 KB>", ok: true)
        let sound = ChatItem(
            kind: .tool, text: "", tool: "sound_phrase",
            input: #"{"parts":[{"id":"a","notes":[[1,0,-9],[2,0,-8]]},{"id":"b","notes":[[1,0,-10]]}]}"#, ok: true)
        let preview = ChatItem(
            kind: .tool, text: "", tool: "audio_listen", input: #"{"scene":"a","picture":true}"#, ok: true)
        var recast = ChatItem(
            kind: .tool, text: "", tool: "audio_listen",
            input: #"{"scene":"a","picture":true,"compare":true,"recast":{"id":"b","voice":"felt"}}"#)
        #expect(
            StudioProgress.recent([pic, sound, preview, recast]) == [
                "Built 3.5s of picture · 19 layers", "Arranged 2 parts · 3 events", "Sent picture and sound for review",
            ])
        #expect(ChatToolNames.action(recast, live: true) == "Comparing two instruments in the mix")
        recast.ok = true
        #expect(StudioProgress.recent([pic, sound, preview, recast]).last == "Prepared two instruments for comparison")
        recast.ok = false
        #expect(StudioProgress.recent([recast]).isEmpty)
    }

    @Test func multiMediumPickerKeepsNamespaceLocksAndTransportAndAppliesAsOneEdit() async throws {
        var scene = Scene(id: "shot", duration: 5)
        scene.nodes = [
            Node(id: "pulse", type: "shape"), Node(id: "other", type: "shape"),
            Node(id: "locked", type: "shape", props: ["_locked": .value(true)]),
        ]
        scene.sounds = ["pulse", "song", "voice", "wind", "off"].map { id in
            var ref = AudioRef(src: "source.wav")
            ref.id = id
            ref.role = ["song": "music", "voice": "voice", "wind": "ambience"][id] ?? "sfx"
            ref.mute = id == "off" ? true : nil
            if id == "pulse" { ref.phrase = SoundPhrase(voice: "wood", notes: [[2.7, 0, -12]]) }
            if id == "song" { ref.offset = 3 }
            return ref
        }
        let box = try TempProject(scenes: [scene])
        defer { box.remove() }
        var samples = Stereo(count: Int(Stereo.rate * 3))
        for i in 0..<Int(Stereo.rate) {
            samples.r[i] = Float(sin(Double(i) * 0.07)) * 0.04
            samples.r[i + Int(Stereo.rate * 2)] = samples.r[i]
        }
        try SceneMix.write(samples, to: box.store.assetsURL.appendingPathComponent("source.wav"))
        let doc = try EditorDocument(url: box.url)
        let before = doc.scene
        doc.selection = "pulse"
        doc.time = 1
        doc.openMoment()
        doc.beginMomentSelection()
        let layer = try #require(doc.availableMomentTargets(role: nil).editable.first { $0.id == "pulse" })
        #expect(doc.availableMomentTargets(role: nil).editable.map(\.id) == ["pulse", "other"])
        #expect(doc.availableMomentTargets(role: .voice).editable.isEmpty)
        #expect(doc.availableMomentTargets(role: .ambience).editable.isEmpty)
        let sound = try #require(doc.availableMomentTargets(role: .sfx).editable.first)
        let music = try #require(doc.availableMomentTargets(role: .music).editable.first)
        #expect(doc.availableMomentTargets(role: .sfx).editable.count == 1)
        #expect(layer.key != sound.key)
        #expect(doc.moment.choosing == [layer.key])
        doc.moment.choosing?.insert(sound.key)
        doc.moment.choosing?.insert(music.key)
        doc.confirmMomentSelection()
        let scope = doc.momentScope()
        #expect(scope.mixed && scope.editable.count == 3)
        let request = MomentRequest(
            scope: scope, before: before, project: doc.project, time: 1, audioInputs: doc.momentAudioInputs())
        let prompt = try request.modelInput("Lift and soften")
        #expect(prompt.contains("\"medium\":\"picture\"") && prompt.contains("\"medium\":\"audio\""))
        #expect(!prompt.contains("source.wav"))
        #expect(throws: MomentError.self) {
            try request.preview([.init(slot: 1, operation: "gainDB", value: -3)], source: "test")
        }
        #expect(throws: MomentError.self) {
            try request.preview([.init(slot: 2, operation: "moveX", value: 6)], source: "test")
        }
        let partial = try request.preview([.init(slot: 1, operation: "scale", value: 107)], source: "test")
        #expect(!partial.changesAudio && partial.changesPicture)
        doc.previewMoment("soften", value: 1)
        let proposal = try #require(doc.moment.proposal)
        #expect(proposal.changesAudio && proposal.changesPicture)
        #expect(abs(doc.time - 2.4) < 0.01)
        #expect(doc.scene == before)
        #expect(doc.momentPicture.node("pulse") != before.node("pulse"))
        doc.auditionMoment(.a)
        #expect(doc.momentPicture == before)
        doc.auditionMoment(.b)
        #expect(doc.momentPicture == proposal.after)
        let deadline = ContinuousClock.now.advanced(by: .seconds(15))
        while doc.soundStudio.comparison.preparing && ContinuousClock.now < deadline {
            try await Task.sleep(for: .milliseconds(50))
        }
        try #require(doc.momentReady)
        doc.applyMoment()
        #expect(doc.moment.receipt != nil)
        #expect(doc.time == 1)
        #expect(doc.scene.sound("song")?.gain != nil)
        #expect(doc.scene.sound("pulse")?.gain != nil)
        #expect(doc.scene.node("pulse") != before.node("pulse"))
        #expect(doc.scene.sound("voice") == before.sound("voice"))
        #expect(doc.scene.sound("wind") == before.sound("wind"))
        #expect(doc.scene.node("other") == before.node("other"))
        doc.undoMoment()
        #expect(doc.scene.nodes == before.nodes && doc.scene.sounds == before.sounds)
        doc.hideMoment()
        doc.setSoundStudioActive(true)
        doc.setSoundRange(from: 0, to: 5)
        doc.openMoment()
        #expect(doc.momentScope().editable.map(\.id) == ["pulse"])
    }
}
