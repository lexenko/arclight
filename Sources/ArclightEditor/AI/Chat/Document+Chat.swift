import ArclightCore
import Foundation

struct ChatEditorNote {
    let text: String
    let hasArtwork: Bool
    let blankMotionProject: Bool

    func creativeDirection(_ style: StyleProfile?, transcript: ChatTranscript, exploreLooks: Bool = true) -> String? {
        guard blankMotionProject, style?.isEmpty != false else { return nil }
        for item in transcript.items.reversed() {
            if item.choice?.stage == .look || item.choice?.stage == .storyboard { return nil }
            if item.attachments?.contains(where: { $0.kind == .image || $0.kind == .pdf }) == true { return nil }
        }
        return ArtDirection.opening(for: transcript.id, exploreLooks: exploreLooks)
    }

    func hasEstablishedLook(_ style: StyleProfile?) -> Bool {
        guard hasArtwork, let style else { return false }
        // A project name, exclusions and generation settings can exist before
        // the first design. None of them describes what to continue.
        return [style.summary, style.medium, style.palette, style.composition, style.promptPrefix]
            .contains { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
            || !style.references.isEmpty || style.themeTokens?.isEmpty == false
    }
}

extension EditorDocument {
    func chatNote() -> ChatEditorNote {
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
        let text =
            ([editor] + language + details
            + [ProjectScript.orientation(store, scene: scene.id, includeScript: Pref.scriptEnabled)]).joined(
                separator: "\n")
        let hasArtwork = store.orderedScenes.contains { scene in scene.nodes.contains { $0.type != "group" } }
        return ChatEditorNote(
            text: text, hasArtwork: hasArtwork,
            blankMotionProject: workspace == .motion && !hasArtwork && store.draftScenes.isEmpty)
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
