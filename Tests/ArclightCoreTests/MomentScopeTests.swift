import Foundation
import Testing

@testable import ArclightCore
@testable import ArclightEditor

struct MomentScopeTests {
    @Test func layerWindowFollowsTheRemainingTargetsInAnyOrder() {
        let scope = MomentScope(
            kind: .layer,
            editable: [
                .init(id: "a", name: "First", span: 5...7), .init(id: "b", name: "Second", span: 1...4),
                .init(id: "c", name: "Third", span: 3...9),
            ])
        #expect(scope.window == 1...9)
        #expect(scope.excluding(["a", "c"]).window == 1...4)
        #expect(scope.excluding(["b", "gone"]).window == 3...9)
        #expect(scope.excluding(["a", "b", "c"]).window == nil)
        #expect(scope.excluding([]) == scope)
    }

    @Test func previewAndSelectionAgreeAtAPartialLastFrame() throws {
        var scene = Scene(id: "shot", duration: 1.01)
        var ref = AudioRef(src: "sample.wav")
        ref.id = "quiet"
        ref.offset = 0.24
        ref.role = "sfx"
        scene.sounds = [ref]
        let clip = AudioClip(ref, fileDuration: 2, sceneDuration: scene.duration)
        let target = MomentScope.Target(
            id: "quiet", name: "Part", span: clip.audibleStart...clip.audibleEnd, role: .sfx)
        let grid = SoundFrameGrid(duration: scene.duration, fps: 30)
        func preview(_ range: SoundTimelineRange) throws -> MomentProposal {
            let scope = MomentScope(kind: .passage(range), editable: [target])
            let request = MomentRequest(
                scope: scope, before: scene, project: Project(name: "shot"), time: 0, audioInputs: [:])
            return try request.preview([MomentEdit(slot: 1, operation: "gainDB", value: -3)], source: "test")
        }
        let selected = grid.range(7, 30)
        #expect(selected.containsClip(clip, duration: scene.duration))
        let reviewed = try preview(selected)
        #expect(reviewed.after.sound("quiet")?.gain != nil)
        #expect(!reviewed.changesPicture && reviewed.changesAudio)
        for range in [grid.range(7, 29), grid.range(8, 30)] {
            #expect(!range.containsClip(clip, duration: scene.duration))
            #expect(throws: MomentError.conflict) { try preview(range) }
        }
    }

    @Test func providerReplyLimitsCountBytesAndEditsIndependently() throws {
        let row = #"[1,"scale",100]"#
        let many = "[" + Array(repeating: row, count: 64).joined(separator: ",") + "]"
        #expect(try MomentEdit.parse(many, targetCount: 1).count == 64)
        let tooMany = "[" + row + "," + many.dropFirst()
        #expect(throws: MomentError.unsupported) { try MomentEdit.parse(String(tooMany), targetCount: 1) }
        let utf8 = #"[[1,"é",1]]"#
        let full = utf8 + String(repeating: " ", count: 8192 - utf8.utf8.count)
        #expect(try MomentEdit.parse(full, targetCount: 1).count == 1)
        #expect(throws: MomentError.unsupported) { try MomentEdit.parse(full + " ", targetCount: 1) }
    }

    @MainActor @Test(.requiresMetal)
    func selectionLimitUsesLayerAndSoundKeysWithoutChangingTimelineSelection() throws {
        let (doc, project) = try makeDoc(scene: Scene(id: "items", duration: 2))
        defer { project.remove() }
        doc.openMoment()
        let layers = Set((0..<64).map { MomentScope.Key(id: "n\($0)", role: nil) })
        let sound = MomentScope.Key(id: "n0", role: .sfx)
        doc.moment.choosing = layers.union([sound])
        doc.confirmMomentSelection()
        #expect(doc.moment.picked == nil && doc.moment.choosing?.count == 65)
        doc.moment.choosing?.remove(.init(id: "n1", role: nil))
        doc.confirmMomentSelection()
        #expect(doc.moment.picked?.count == 64)
        #expect(doc.moment.picked?.contains(sound) == true)
        #expect(doc.moment.picked?.contains(.init(id: "n0", role: nil)) == true)
        #expect(doc.selection == nil && doc.selectedSound == nil)
    }
}
