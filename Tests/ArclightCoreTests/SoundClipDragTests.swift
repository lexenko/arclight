import Foundation
import Testing

@testable import ArclightCore
@testable import ArclightEditor

@MainActor @Suite(.serialized)
struct SoundClipDragTests {
    private let box = CGRect(x: 80, y: 18, width: 320, height: 88)

    private func reference(offset: Double = 1) throws -> (EditorDocument, TempProject, AudioClip) {
        var ref = AudioRef(src: "hit.wav")
        ref.offset = offset
        var scene = Scene(id: "track", duration: 5)
        scene.audio = ref
        scene.markers = [Marker(name: "cue", t: 2.27)]
        let (doc, project) = try makeDoc(scene: scene)
        return (doc, project, AudioClip(ref, fileDuration: 3, sceneDuration: scene.duration))
    }

    @Test func movePromotesLegacyKeyOnceAndUndoesAsOneEdit() throws {
        var scene = Scene(id: "old", duration: 8)
        let ref = AudioRef(src: "hit.wav")
        scene.sounds = [ref, ref]
        let (doc, project) = try makeDoc(scene: scene)
        defer { project.remove() }
        let map = TimeMap(doc: doc, width: 800)
        let clip = AudioClip(ref, fileDuration: 2, sceneDuration: scene.duration)
        var drag = SoundClipDrag(key: .legacy(index: 1, src: ref.src), hit: .body, baseClip: clip, baseBox: box)
        var assignedID: String?
        doc.beginGesture()
        for delta in [1.0, 1.2345678] {
            drag.update(
                translation: CGSize(width: delta * map.pps, height: 0), location: .zero,
                map: map, bypassSnap: true, doc: doc)
            let id = try #require(doc.selectedSound)
            if let assignedID { #expect(id == assignedID) } else { assignedID = id }
            #expect(drag.key == .sound(id: id))
            #expect(doc.scene.sounds?.last?.id == id)
        }
        doc.endGesture()
        #expect(doc.scene.sounds?.last?.offset == 1.234568)
        #expect(doc.scene.sounds?.first == ref)
        doc.undo()
        #expect(doc.scene.sounds == scene.sounds)
        #expect(!doc.canUndo)
    }

    @Test func moveSnapsToMarkerUnlessOptionIsHeld() throws {
        let (doc, project, clip) = try reference()
        defer { project.remove() }
        doc.snapping = true
        let map = TimeMap(doc: doc, width: 800)
        var drag = SoundClipDrag(key: .reference, hit: .body, baseClip: clip, baseBox: box)
        let delta = CGSize(width: 1.28 * map.pps, height: 0)
        drag.update(translation: delta, location: .zero, map: map, bypassSnap: false, doc: doc)
        #expect(doc.scene.audio?.offset == 2.27)
        drag.update(translation: delta, location: .zero, map: map, bypassSnap: true, doc: doc)
        #expect(doc.scene.audio?.offset == 2.28)
        drag.update(
            translation: CGSize(width: -map.pps, height: 0), location: .zero, map: map, bypassSnap: true, doc: doc)
        #expect(doc.scene.audio?.offset == nil)
    }

    @Test func fadesMeasureFromAudibleEdgesAndRespectFrameOrMillisecondPrecision() throws {
        let (doc, project, clip) = try reference(offset: -0.5)
        defer { project.remove() }
        let map = TimeMap(doc: doc, width: 1000)
        var fadeIn = SoundClipDrag(key: .reference, hit: .fadeIn, baseClip: clip, baseBox: box)
        var fadeOut = SoundClipDrag(key: .reference, hit: .fadeOut, baseClip: clip, baseBox: box)
        func point(_ t: Double) -> CGPoint { CGPoint(x: map.x(t), y: 0) }
        fadeIn.update(translation: .zero, location: point(0.1234), map: map, bypassSnap: false, doc: doc)
        let frames = (0.1234 * doc.fps).rounded() / doc.fps
        #expect(doc.scene.audio?.fadeIn == frames)
        #expect(fadeIn.readout == "In \(Int((frames * 1000).rounded())) ms")
        fadeOut.update(translation: .zero, location: point(2.3766), map: map, bypassSnap: true, doc: doc)
        #expect(doc.scene.audio?.fadeIn == frames)
        #expect(doc.scene.audio?.fadeOut == 0.123)
        #expect(fadeOut.readout == "Out 123 ms")
        fadeIn.update(translation: .zero, location: point(6), map: map, bypassSnap: true, doc: doc)
        fadeOut.update(translation: .zero, location: point(4), map: map, bypassSnap: true, doc: doc)
        #expect(doc.scene.audio?.fadeIn == 2.5)
        #expect(doc.scene.audio?.fadeOut == nil)
    }

    @Test func gainDetentClearsOverrideAndLowerStopSilences() throws {
        let (doc, project, clip) = try reference()
        defer { project.remove() }
        let map = TimeMap(doc: doc, width: 800)
        var drag = SoundClipDrag(key: .reference, hit: .gain, baseClip: clip, baseBox: box)
        func move(to value: Double) {
            let delta = SoundClipGeometry.gainY(value, in: box) - SoundClipGeometry.gainY(1, in: box)
            drag.update(
                translation: CGSize(width: 0, height: delta), location: .zero, map: map, bypassSnap: false, doc: doc)
        }
        move(to: 0.5123)
        #expect(doc.scene.audio?.gain == 0.512)
        move(to: 1.03)
        #expect(doc.scene.audio?.gain == nil)
        move(to: 0.0015)
        #expect(doc.scene.audio?.gain == 0)
        #expect(drag.readout == AudioClip.dB(0))
    }

    @Test func trimUsesOriginalEdgeAndPreservesSourceAlignment() throws {
        let (doc, project, clip) = try reference()
        defer { project.remove() }
        let map = TimeMap(doc: doc, width: 800)
        var leading = SoundClipDrag(key: .reference, hit: .trimIn, baseClip: clip, baseBox: box)
        for delta in [0.25, 0.75] {
            leading.update(
                translation: CGSize(width: delta * map.pps, height: 0), location: .zero,
                map: map, bypassSnap: true, doc: doc)
            #expect(doc.scene.audio?.offset == 1 + delta)
            #expect(doc.scene.audio?.trim == delta)
        }
        let updated = AudioClip(try #require(doc.scene.audio), fileDuration: 3, sceneDuration: 5)
        var trailing = SoundClipDrag(key: .reference, hit: .trimOut, baseClip: updated, baseBox: box)
        trailing.update(
            translation: CGSize(width: -map.pps, height: 0), location: .zero, map: map, bypassSnap: true, doc: doc)
        #expect(doc.scene.audio?.length == 1.25)
        #expect(doc.scene.audio?.trim == 0.75)
        #expect(doc.scene.audio?.offset == 1.75)
    }
}
