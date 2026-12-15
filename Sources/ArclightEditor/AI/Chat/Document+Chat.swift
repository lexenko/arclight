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
        let details = selectedLayerIds.sorted().prefix(5).compactMap { id -> String? in
            guard let node = scene.node(id) else { return nil }
            let fields = ["text", "src", "x", "y", "width", "height", "scale", "rotation", "opacity"].compactMap {
                key in
                node.props[key].map { key + "=" + ChatPrompt.compact($0.json).prefix(80) }
            }
            return "\(id) (\(node.type)) " + fields.joined(separator: " ")
        }
        let editor = ChatPrompt.editorNote(
            workspace: workspace.rawValue, target: open, selection: selectedIds.sorted(),
            time: workspace == .motion ? time : nil)
        let language =
            project.language.map { ["Preview and export language: " + $0 + ". Keep original layers shared."] } ?? []
        return
            ([editor] + language + details
            + [ProjectScript.orientation(store, scene: scene.id, includeScript: Pref.scriptEnabled)]).joined(
                separator: "\n")
    }

    func pinSelectionToChat(_ layers: [String]? = nil) {
        guard Pref.chatEnabled else { return }
        layerNoteReferences(layers).forEach { chat.annotate($0) }
    }

    func layerNoteReferences(_ layers: [String]? = nil) -> [String] {
        let scope: String
        if case .artboard(let page, let board) = target {
            scope = "thumbnail \(page) · \(board)"
        } else {
            scope = "\(scene.id) · \(String(format: "%.2f", viewTime))s"
        }
        return (layers ?? selectedLayerIds.sorted()).map { "[\(scope) · @\($0)]" }
    }

    func chatCheckpoint() -> [String: Int] {
        guard saveNow().succeeded else { return [:] }
        _ = try? store.reload()
        return store.scenes.mapValues(\.rev)
    }

    @discardableResult func revertChat(to checkpoint: [String: Int]) -> [String] {
        guard saveNow().succeeded else { return [] }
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
