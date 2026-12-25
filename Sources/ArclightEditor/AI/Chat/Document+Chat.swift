import ArclightCore
import Foundation

struct ChatEditorNote {
    let text: String
    let hasArtwork: Bool
    let blankMotionProject: Bool
    var audioState: AudioSceneState? = nil

    func creativeDirection(_ style: StyleProfile?, transcript: ChatTranscript, exploreLooks: Bool = true) -> String? {
        guard blankMotionProject, style?.isEmpty != false else { return nil }
        for item in transcript.items.reversed() {
            if item.choice?.stage == .look || item.choice?.stage == .storyboard { return nil }
            if item.attachments?.contains(where: { $0.kind == .image || $0.kind == .pdf }) == true { return nil }
        }
        return ArtDirection.opening(for: transcript.id, exploreLooks: exploreLooks)
    }

    func hasEstablishedLook(_ style: StyleProfile?) -> Bool {
        guard let style, hasArtwork || style.fromLibrary == true else { return false }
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
        let sound = selectedSound.map { soundNoteReferences($0).map { "Selected audio: " + $0 } } ?? []
        var studio = [String]()
        if workspace == .motion, soundStudio.active, case .scene(let id) = target, id == scene.id {
            if let range = soundStudio.range {
                studio.append(
                    "Sound Studio selection [\(range.startSeconds), \(range.endSeconds)) seconds. For an unscoped sound edit preserve audio outside this span. Explicit requests and attached ranges take priority."
                )
            }
            let comparison = soundStudio.comparison
            if comparison.active, comparison.hasBaseline {
                let side = comparison.side == .a ? "A" : "B"
                let b = comparison.candidateScene == nil ? "current scene" : "candidate snapshot"
                studio.append(
                    "Sound Studio comparison selected \(side). A is the saved reference, B is the \(b). Snapshots are local to the editor. Edit only the current scene."
                )
            }
        }
        let text =
            ([editor] + language + details + sound + studio
            + [ProjectScript.orientation(store, scene: scene.id, includeScript: Pref.scriptEnabled)]).joined(
                separator: "\n")
        let hasArtwork = store.orderedScenes.contains { scene in scene.nodes.contains { $0.type != "group" } }
        return ChatEditorNote(
            text: text, hasArtwork: hasArtwork,
            blankMotionProject: workspace == .motion && !hasArtwork && store.draftScenes.isEmpty,
            audioState: AudioSceneState(scene: scene, project: project))
    }

    func pinSelectionToChat(_ layers: [String]? = nil) {
        guard Pref.chatEnabled else { return }
        if layers == nil, let selectedSound {
            soundNoteReferences(selectedSound).forEach { chat.annotate($0) }
            return
        }
        layerNoteReferences(layers).forEach { chat.annotate($0) }
    }

    // Snapshot the clip when the user opens the note. The playhead and selection may
    // have changed by the time the draft is sent. Never attach audio to a text note.
    func soundNoteReferences(_ id: String, at cursor: Double? = nil) -> [String] {
        let primary = id == Self.sceneAudioId
        guard let ref = primary ? scene.audio : scene.sound(id) else { return [] }
        let name = (ref.src as NSString).lastPathComponent
        let target = primary ? "Scene audio" : "Sound \(id)"
        let clip = soundClip(ref)?.0
        let start = ref.offset ?? 0
        let end = clip?.audibleEnd ?? ref.length.map { min(scene.duration, start + $0) }
        func seconds(_ t: Double) -> String { String(format: "%.3fs", locale: Locale(identifier: "en_US_POSIX"), t) }
        let range = seconds(start) + (end.map { "–" + seconds($0) } ?? "")
        let t = cursor ?? viewTime
        let point =
            t >= max(0, start) && t < (end ?? (cursor == nil ? start : scene.duration))
            ? " · at \(seconds(t))" : ""
        return ["[\(scene.id) · \(target) · \(range)\(point) · \(name)]"]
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
