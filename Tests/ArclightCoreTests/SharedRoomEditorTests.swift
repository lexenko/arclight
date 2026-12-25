import Testing

@testable import ArclightCore
@testable import ArclightEditor

@Suite struct SharedRoomEditorTests {
    @Test @MainActor func roomPresetsAmountUndoAndSave() throws {
        let (doc, project) = try makeDoc(scene: Scene(id: "studio"))
        defer { project.remove() }
        doc.setSharedRoomAmount(0.25)
        #expect(!doc.canUndo)
        doc.setSharedRoom(.hall)
        #expect(doc.scene.room == RoomSpace(preset: .hall))
        doc.setSharedRoomAmount(0.67)
        doc.setSharedRoomAmount(.nan)
        doc.setSharedRoomAmount(1.1)
        doc.setSharedRoom(.intimate)
        let customized = RoomSpace(preset: .intimate, mix: 0.67)
        #expect(doc.scene.room == customized)
        doc.setSharedRoomAmount(nil)
        #expect(doc.scene.room == RoomSpace(preset: .intimate))
        doc.undo()
        #expect(doc.scene.room == customized)
        doc.setSharedRoom(nil)
        #expect(doc.scene.room == nil)
        doc.undo()
        #expect(doc.saveNow().succeeded)
        #expect(try ProjectStore(url: project.url).scene("studio").room == customized)
        doc.redo()
        #expect(doc.saveNow().succeeded)
        #expect(try ProjectStore(url: project.url).scene("studio").room == nil)
    }
}
