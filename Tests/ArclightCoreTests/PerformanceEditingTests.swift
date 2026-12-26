import AppKit
import Foundation
import Testing

@testable import ArclightCore
@testable import ArclightEditor

@MainActor @Suite(.serialized) struct PerformanceEditingTests {
    private func voice(_ phrase: SoundPhrase, in box: TempProject, duration: Double = 3) throws -> EditorDocument {
        let audio = try phrase.render(
            resolvedSample: try phrase.sample.map { try box.store.audioAssetURL($0) },
            available: duration)
        var ref = AudioRef(src: try SoundPhrase.printAsset(audio, id: "part", store: box.store))
        ref.id = "part"
        ref.role = "music"
        ref.gain = 0.8
        var scene = Scene(id: "stage", duration: duration)
        scene.nodes = [Node(id: "square", type: "shape")]
        ref.phrase = phrase
        scene.sounds = [ref]
        _ = try box.store.save(scene: scene, summary: "Test sound")
        let doc = try EditorDocument(url: box.url)
        doc.setSoundStudioActive(true)
        return doc
    }

    private func part(_ doc: EditorDocument) throws -> SoundClipPlacement {
        try #require(doc.soundStemLayout().placement(for: .sound(id: "part")))
    }

    @Test func beatsTrimAndRateMapBothWaysWithoutRewritingUnrelatedRows() throws {
        let rows = [[4.0, 66, -13, 0.40, -0.3, 0.07], [1, 65, -18], [4, 68, -17], [0, 72, -18]]
        let phrase = SoundPhrase(
            voice: "felt", bpm: 120, notes: rows, dynamics: [[0, 1], [5, 0.7]],
            effort: 0.3, glideMs: 40, legato: true, translate: "small", seed: 6)
        var ref = AudioRef(src: "test.wav")
        ref.offset = 1.75
        ref.trim = 0.25
        ref.rate = 2
        ref.phrase = phrase
        let part = try #require(PhraseTimeline(ref: ref, duration: 6))
        #expect(part.visible.map(\.id) == [1, 0, 2])
        #expect(part.events[0].time == 2.5)
        #expect(part.events[0].gate == 0.1)
        #expect(part.name(for: 60) == "C4")
        var e = part.events[0]
        e.time += 0.5
        e.gate = 0.125
        e.pitch += 1
        e.db -= 2
        var expected = rows
        expected[0] = [6, 67, -15, 0.5, -0.3, 0.07]
        let changed = try part.applying(.update(e))
        #expect(changed.phrase == phrase.replacingNotes(expected))
        #expect(changed.selection == 0)
        #expect(try part.applying(.delete(0)).selection == 1)
        #expect(throws: ModelError.self) { try part.applying(.delete(3)) }
        e.time = -1
        #expect(throws: ModelError.self) { try part.applying(.update(e)) }
        ref.loop = true
        #expect(PhraseTimeline(ref: ref, duration: 6) == nil)
        ref.loop = nil
        ref.reverse = true
        #expect(PhraseTimeline(ref: ref, duration: 6) == nil)
    }

    @Test func pitchAndGateEditsUseCorrectGestureAndTime() throws {
        let box = try TempProject()
        defer { box.remove() }
        let doc = try voice(SoundPhrase(voice: "felt", notes: [[0.5, 61, -16, 0.5], [0.5, 66, -18, 0.4]]), in: box)
        let p = try part(doc)
        #expect(SoundPartAction(p) == .performance("2 notes"))
        let perf = try #require(p.performance)
        let map = TimeMap(doc: doc, width: 920)
        let grid = PerformanceGrid(perf, rect: CGRect(x: 0, y: 0, width: 920, height: 200), map: map, compact: false)
        let e = perf.events[1]
        let rect = grid.box(e)
        let hit = try #require(grid.hit(CGPoint(x: rect.midX, y: rect.midY)))
        #expect(hit.event.id == 1 && hit.handle == .move)
        let moved = grid.drag(hit, by: CGSize(width: map.pps * 0.125, height: -grid.step), fps: 30, snap: false)
        #expect(moved.time == 0.625 && moved.pitch == 67)
        let trim = try #require(grid.hit(CGPoint(x: rect.maxX - 2, y: rect.midY)))
        #expect(trim.handle == .trailing)
        let clipped = grid.drag(trim, by: CGSize(width: -map.pps * 0.1, height: 0), fps: 30, snap: false)
        #expect(abs((clipped.gate ?? 0) - 0.3) < 0.0001)
        let leading = try #require(grid.hit(CGPoint(x: rect.minX + 2, y: rect.midY)))
        #expect(leading.handle == .leading)
        let shortened = grid.drag(leading, by: CGSize(width: map.pps * 0.2, height: 0), fps: 30, snap: true)
        #expect(abs(shortened.time - 0.7) < 0.0001)
        #expect(abs((shortened.gate ?? 0) - 0.2) < 0.0001)
    }

    @Test func openingAPartRevealsTheHiddenEditorWithoutChangingTheMix() throws {
        let box = try TempProject()
        defer { box.remove() }
        let saved = Pref.store.object(forKey: Pref.timelineVisible)
        defer { PrefChanges.shared.write(Pref.timelineVisible, saved) }
        PrefChanges.shared.write(Pref.timelineVisible, false)
        let doc = try voice(SoundPhrase(voice: "felt", notes: [[0.25, 60, -15, 0.2]]), in: box)
        let clip = try part(doc)
        let scene = doc.scene
        doc.inspectStudioClip(clip)
        #expect(!Pref.store.bool(forKey: Pref.timelineVisible))
        doc.openPerformance(clip)
        #expect(Pref.store.bool(forKey: Pref.timelineVisible))
        #expect(doc.soundStudio.performance?.key == clip.key)
        #expect(doc.scene == scene)
    }

    @Test func renderedNotesSurviveSaveUndoRedoAndReopen() async throws {
        let box = try TempProject()
        defer { box.remove() }
        let doc = try voice(
            SoundPhrase(voice: "felt", notes: [[0.125, 59, -16, 0.2], [1.6, 62, -19, 0.26]]), in: box)
        let p = try part(doc)
        let original = doc.scene
        let before = try Data(contentsOf: doc.store.audioAssetURL(p.ref.src))
        doc.openPerformance(p, event: 0)
        let perf = try #require(doc.focusedPerformance)
        var e = perf.events[0]
        e.time = 0.65
        e.pitch += 2
        e.gate = 0.3
        e.db -= 1
        let task = try #require(doc.editEvent(.update(e), in: p))
        await task.value
        let changed = try part(doc)
        #expect(changed.ref.src != p.ref.src)
        #expect(changed.ref.gain == 0.8)
        #expect(changed.ref.phrase?.notes.first == [0.65, 61, -17, 0.3])
        #expect(changed.ref.phrase?.notes.last == p.ref.phrase?.notes.last)
        #expect(doc.scene.nodes == original.nodes)
        #expect(try Data(contentsOf: doc.store.audioAssetURL(p.ref.src)) == before)
        let rendered = try SceneMix.checkedRender(doc.scene, assets: doc.assets)
        #expect(rendered.mix.l.prefix(Int(Stereo.rate * 0.64)).allSatisfy { $0 == 0 })
        #expect(rendered.mix.l.prefix(Int(Stereo.rate * 0.9)).contains { abs($0) > 0.001 })
        #expect(doc.saveNow().succeeded)
        doc.undo()
        #expect(doc.scene.sounds == original.sounds)
        doc.redo()
        #expect(doc.scene.sound("part") == changed.ref)
        #expect(doc.saveNow().succeeded)
        let reopened = try EditorDocument(url: box.url)
        #expect(reopened.scene.sound("part") == changed.ref)
        let after = try SceneMix.checkedRender(reopened.scene, assets: reopened.assets)
        #expect(rendered.mix.l == after.mix.l)
        #expect(rendered.mix.r == after.mix.r)
        #expect(doc.editEvent(.delete(0), in: p) == nil)
        #expect(doc.scene.sound("part") == changed.ref)
    }

    @Test func copyAndDeleteRecordedHitsWithoutLosingTheSource() async throws {
        let box = try TempProject()
        defer { box.remove() }
        let hit = SoundPhrase(voice: "motion-pressure", notes: [[1.375, 0, -16]])
        let doc = try voice(hit, in: box)
        let p = try part(doc)
        doc.openPerformance(p)
        let perf = try #require(doc.focusedPerformance)
        #expect(!perf.instrument.pitched && perf.countLabel == "1 hit")
        #expect(SoundPartAction(p) == .performance("1 hit"))
        #expect(p.firstScheduledCue == 1.375)
        let copy = try #require(doc.editEvent(.duplicate(0), in: p))
        await copy.value
        let twice = try part(doc)
        #expect(twice.ref.phrase?.notes == [[1.375, 0, -16], [1.875, 0, -16]])
        #expect(doc.soundStudio.performance?.index == 1)
        #expect(twice.clip.audibleEnd > 1.875)
        let remove = try #require(doc.editEvent(.delete(1), in: twice))
        await remove.value
        let last = try part(doc)
        #expect(last.ref.phrase == hit)
        #expect(doc.editEvent(.delete(0), in: last) == nil)
        #expect(doc.scene.sound("part") == nil)
        #expect(doc.soundStudio.performance == nil)
        doc.undo()
        #expect(doc.scene.sound("part") == last.ref)
        #expect(FileManager.default.fileExists(atPath: doc.assets.appendingPathComponent(p.ref.src).path))
    }

    @Test func insertDuplicateAndChangeInstrumentAreReversible() async throws {
        let box = try TempProject()
        defer { box.remove() }
        let recipe = SoundPhrase(
            voice: "piano", bpm: 120,
            notes: [[0.5, 60, -16, 0.5, -0.3, 0.01], [1, 60, -18]], effort: 0.4, seed: 97)
        let doc = try voice(recipe, in: box)
        let p = try part(doc)
        doc.openPerformance(p, event: 0)
        let perf = try #require(doc.focusedPerformance)
        let duplicate = try #require(try perf.applying(.duplicate(0)).phrase)
        #expect(duplicate.notes.last == [0.75, 60, -16, 0.5, -0.3, 0.01])
        #expect(throws: ModelError.self) { try perf.applying(.insert(like: 0, time: 0.5, pitch: 60)) }
        #expect(throws: ModelError.self) { try perf.applying(.voice("motion-pressure")) }
        let insert = try #require(doc.editEvent(.insert(like: 0, time: 1.25, pitch: 63), in: p))
        await insert.value
        #expect(doc.soundStudio.performance?.index == 2)
        let added = try part(doc)
        #expect(added.ref.phrase?.notes.last == [2.5, 63, -16, 0.5, -0.3, 0.01])
        let change = try #require(doc.editEvent(.voice("felt"), in: added))
        await change.value
        let changed = try part(doc)
        #expect(changed.ref.phrase == added.ref.phrase?.revoiced("felt"))
        #expect(changed.ref.src != added.ref.src && changed.ref.gain == p.ref.gain)
        #expect(doc.soundStudio.performance?.index == 2)
        doc.undo()
        #expect(doc.scene.sound("part") == added.ref)
        doc.undo()
        #expect(doc.scene.sound("part") == p.ref)
        let selected = try #require(doc.soundStudio.performance?.index)
        #expect(perf.events.indices.contains(selected))
        doc.redo()
        doc.redo()
        #expect(doc.scene.sound("part") == changed.ref)
        #expect(doc.saveNow().succeeded)
        let reopened = try EditorDocument(url: box.url)
        #expect(reopened.scene.sound("part") == changed.ref)
    }

    @Test func undoDuringPrintCancelsOnlyThatEdit() async throws {
        let box = try TempProject()
        defer { box.remove() }
        let doc = try voice(SoundPhrase(voice: "felt", notes: [[0.25, 61, -16, 0.5]]), in: box)
        let p = try part(doc)
        doc.openPerformance(p)
        let task = try #require(doc.editEvent(.duplicate(0), in: p))
        #expect(doc.soundStudio.printing != nil && doc.canUndo)
        doc.undo()
        await task.value
        #expect(doc.soundStudio.printing == nil)
        #expect(doc.scene.sound("part") == p.ref)
        #expect(doc.soundStudio.performance?.index == 0)
    }

    @Test func rawRecordingSplitsPreserveStereoTimingAndCanUndo() throws {
        var ref = AudioRef(src: "raw.wav")
        ref.id = "part"
        ref.role = "sfx"
        ref.offset = 0.12345
        ref.trim = 0.071231
        ref.gain = 0.72
        ref.pan = -0.1
        var scene = Scene(id: "stage", duration: 4)
        scene.sounds = [ref]
        let box = try TempProject(scenes: [scene])
        defer { box.remove() }
        var s = Stereo(count: 133397)
        for i in [21000, 35000, 65000, 66000, 93122] {
            s.l[i] = 0.52
            s.r[i + 13] = -0.74
        }
        try SceneMix.write(s, to: box.store.assetsURL.appendingPathComponent(ref.src))
        let doc = try EditorDocument(url: box.url)
        let p = try part(doc)
        #expect(p.separatedClips.count == 4)
        #expect(SoundPartAction(p) == .split(4))
        let before = try SceneMix.checkedRender(doc.scene, assets: doc.assets).mix
        doc.splitRecording(p)
        #expect(doc.scene.sounds?.count == 4)
        #expect(Set(doc.scene.sounds?.compactMap(\.id) ?? []).count == 4)
        #expect(doc.scene.sounds?.allSatisfy({ $0.src == ref.src && $0.gain == ref.gain }) == true)
        let after = try SceneMix.checkedRender(doc.scene, assets: doc.assets).mix
        #expect(before.l == after.l && before.r == after.r)
        doc.undo()
        #expect(doc.scene.sounds == [ref])
        doc.splitRecording(p, at: 1.12229)
        #expect(doc.scene.sounds?.count == 2)
        let manual = try SceneMix.checkedRender(doc.scene, assets: doc.assets).mix
        #expect(before.l == manual.l && before.r == manual.r)
    }
}
