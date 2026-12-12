import ArclightCore
import Foundation

extension EditorDocument {
    func chatNote() -> String {
        let open: String?
        switch target {
        case .scene(let id): open = "scene \(id)"
        case .artboard(let t, let a): open = "thumbnail \(t), artboard \(a)"
        case .none: open = nil
        }
        return ChatPrompt.editorNote(
            workspace: workspace.rawValue, target: open, selection: selectedIds.sorted(),
            time: workspace == .motion ? time : nil)
    }

    func chatCheckpoint() -> [String: Int] {
        saveNow()
        _ = try? store.reload()
        return store.scenes.mapValues(\.rev)
    }

    @discardableResult func revertChat(to checkpoint: [String: Int]) -> [String] {
        saveNow()
        _ = try? store.reload()
        var done: [String] = []
        for (id, rev) in checkpoint.sorted(by: { $0.key < $1.key }) {
            guard let cur = store.scenes[id], cur.rev != rev else { continue }
            if case .scene(let open) = target, open == id {
                guard snapshotScene(rev) != nil else { continue }
                restore(rev: rev)
                done.append(id)
            } else if let old = store.snapshot(id, rev: rev),
                (try? store.save(scene: old, summary: "Revert chat turn", source: .editor)) != nil
            {
                done.append(id)
            }
        }
        stamps = fileStamps()
        flash(done.isEmpty ? "Nothing to put back" : "Put back \(done.count) scene\(done.count == 1 ? "" : "s")")
        return done
    }

    func chatFrame() -> URL? {
        guard let img = preview(scene, time: viewTime, width: 1280) else { return nil }
        let name = workspace == .motion ? String(format: "%@ at %.2fs.png", scene.id, viewTime) : "\(scene.id).png"
        let u = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
            .appendingPathComponent(name)
        try? FileManager.default.createDirectory(at: u.deletingLastPathComponent(), withIntermediateDirectories: true)
        guard (try? ImageFile.writePNG(img, to: u)) != nil else { return nil }
        return u
    }
}
