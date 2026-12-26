import ArclightCore
import Foundation
import SwiftUI

enum Workspace: String, CaseIterable, Identifiable {
    case motion, thumbnail
    var id: String { rawValue }
    var title: String { self == .motion ? "Motion" : "Thumbnails (Preview)" }
    var symbol: String { self == .motion ? "film" : "photo.on.rectangle" }

    func nextItem(in store: ProjectStore) -> (id: String, name: String) {
        func next<Record>(_ records: [String: Record], prefix: String, name: String) -> (String, String) {
            var number = records.count + 1
            while records["\(prefix)-\(number)"] != nil { number += 1 }
            return ("\(prefix)-\(number)", "\(name) \(number)")
        }
        switch self {
        case .motion: return next(store.scenes, prefix: "scene", name: "Scene")
        case .thumbnail: return next(store.thumbnails, prefix: "thumbnail", name: "Thumbnail")
        }
    }
}

/// Motion and Sound share the same scene on disk. A tab names the editor
/// destination separately so an artboard can return directly to Sound.
enum EditorMode: String {
    case motion, sound, thumbnail

    var workspace: Workspace { self == .thumbnail ? .thumbnail : .motion }
}

enum EditTarget: Equatable {
    case scene(String)
    case artboard(thumbnail: String, artboard: String)
    case none

    var thumbnailId: String? { if case .artboard(let p, _) = self { return p }; return nil }
    var artboardId: String? { if case .artboard(_, let a) = self { return a }; return nil }
}

/// The editor always displays a Scene. For an artboard the page owns its revision,
/// so resolve the board and its edit destination from the same page snapshot.
struct WorkspaceContent {
    let target: EditTarget
    let scene: Scene

    private init(target: EditTarget, scene: Scene) {
        self.target = target
        self.scene = scene
    }

    static let empty = Self(target: .none, scene: Scene(id: "~none", duration: 5))

    init(_ scene: Scene) {
        self.init(target: .scene(scene.id), scene: scene)
    }

    init(_ board: Artboard, in page: Thumbnail) {
        self.init(
            target: .artboard(thumbnail: page.id, artboard: board.id),
            scene: board.asScene(thumbnail: page.id, rev: page.rev))
    }

    /// Activity links must address the exact board. A stale link must never
    /// redirect a restore operation to its first surviving sibling.
    init?(id: String, in store: ProjectStore) {
        if let separator = id.firstIndex(of: "~") {
            let pageID = String(id[..<separator])
            let boardID = String(id[id.index(after: separator)...])
            guard let page = store.thumbnails[pageID], let board = page.artboard(boardID) else { return nil }
            self.init(board, in: page)
        } else {
            guard let scene = store.scenes[id] else { return nil }
            self.init(scene)
        }
    }

    static func resolve(_ workspace: Workspace, in store: ProjectStore, restoring previous: EditTarget? = nil) -> Self {
        switch workspace {
        case .motion:
            if case .scene(let id) = previous, let scene = store.scenes[id], !scene.isDraft { return Self(scene) }
            if let first = store.orderedScenes.first { return Self(first) }
        case .thumbnail:
            if case .artboard(let pid, let aid) = previous,
                let page = store.thumbnails[pid], let board = page.artboard(aid)
            {
                return Self(board, in: page)
            }
            if let page = store.orderedThumbnails.first, let board = page.artboards.first {
                return Self(board, in: page)
            }
        }
        return .empty
    }
}

extension EditorDocument {
    var isThumbnail: Bool { workspace == .thumbnail }
    var isEmptyWorkspace: Bool { target == .none }

    var editorMode: EditorMode {
        if let switching { return switching }
        if isThumbnail { return .thumbnail }
        return soundStudio.active ? .sound : .motion
    }

    func switchWorkspace(_ mode: EditorMode) {
        guard mode != editorMode else { return }
        if mode.workspace == workspace || Motion.reduce {
            switching = nil
            activate(mode)
            return
        }

        // Only a different project target needs a cutover. Keep the tab bar live
        // and ignore callbacks superseded by a more recent click or keystroke.
        let fade = 0.09
        withMotion(.easeIn(duration: fade)) { switching = mode }
        DispatchQueue.main.asyncAfter(deadline: .now() + fade) { [weak self] in
            guard let self, self.switching == mode else { return }
            self.activate(mode)
            // The target swap disables implicit animation. Finish in a fresh
            // transaction so the new surface can fade in, even for empty projects.
            DispatchQueue.main.async { [weak self] in
                guard let self, self.switching == mode else { return }
                withMotion(UI.fade) { self.switching = nil }
            }
        }
    }

    private func activate(_ mode: EditorMode) {
        if workspace != mode.workspace { setWorkspace(mode.workspace) }
        guard workspace == mode.workspace, workspace == .motion else { return }
        setSoundStudioActive(mode == .sound, framing: .keep)
    }

    func setWorkspace(_ ws: Workspace) {
        guard ws != workspace else { return }
        guard saveNow().succeeded else { return }
        lastTargets[workspace] = target
        var t = Transaction()
        t.disablesAnimations = true
        withTransaction(t) {
            var p = store.project
            p.workspace = ws.rawValue
            do { try store.update(project: p) } catch { flash(String(describing: error)); return }
            workspace = ws
            notedProjectWrite()
            open(.resolve(ws, in: store, restoring: lastTargets[ws]))
        }
    }

    func open(_ content: WorkspaceContent) {
        install(content)
        project = effectiveProject()
        stateChanged()
    }

    func open(thumbnail id: String, artboard: String? = nil) {
        guard saveNow().succeeded else { return }
        guard let page = store.thumbnails[id], let board = page.artboard(artboard) ?? page.artboards.first else {
            return
        }
        open(WorkspaceContent(board, in: page))
    }

    func open(sceneOrArtboard id: String) -> Bool {
        guard saveNow().succeeded, let content = WorkspaceContent(id: id, in: store) else { return false }
        switch content.target {
        case .scene:
            if workspace != .motion { workspace = .motion }
            switchTo(content.scene)
        case .artboard:
            if workspace != .thumbnail { workspace = .thumbnail }
            open(content)
        case .none: return false
        }
        return true
    }

    func switchTo(_ scene: Scene) {
        install(WorkspaceContent(scene))
    }

    private func install(_ content: WorkspaceContent) {
        resetMoment()
        savePending?.cancel()
        savePending = nil
        target = content.target
        if case .scene = target { project = store.project }
        scene = content.scene
        syncedScene = content.scene
        baseRev = content.scene.rev
        undoStack.removeAll(); redoStack.removeAll()
        timelineUI.selectedKeys = []
        timelineUI.focused = false
        selection = nil; selectedSound = nil; multiSelection = []; soloIds = []; workArea = nil; flashIds = []
        marquee = nil; aiPrompt = nil
        resetSoundStudioForTarget()
        playing = false; time = 0
        zoomToFit(animated: false)
    }
}
