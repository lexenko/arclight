import ArclightCore
import Foundation

extension EditorDocument {

    func scheduleSave() {
        savePending?.cancel()
        let w = DispatchWorkItem { [weak self] in self?.saveNow() }
        savePending = w
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4, execute: w)
    }

    enum SaveOutcome: Equatable {
        case unchanged, saved, failed(String)
        var succeeded: Bool {
            if case .failed = self { return false }
            return true
        }
    }

    @discardableResult func saveNow() -> SaveOutcome {
        savePending?.cancel(); savePending = nil
        if scene == syncedScene || target == .none {
            saveFailure = nil
            return .unchanged
        }
        do {
            let diff = SceneDiff.diff(syncedScene, scene)
            let revision: Int
            switch target {
            case .none: return .unchanged
            case .scene:
                revision = try store.save(scene: scene, expectedRev: baseRev, summary: diff.summary, source: .editor)
                    .rev
            case .artboard(let pid, let aid):
                revision = try store.save(
                    artboardScene: scene, thumbnail: pid, artboard: aid, expectedRev: baseRev, summary: diff.summary,
                    source: .editor
                ).rev
            }
            ActivityLog.append(
                ActivityEntry(
                    source: .editor, tool: "edit", scene: scene.id, summary: diff.summary,
                    changed: diff.all.isEmpty ? nil : diff.all, revBefore: baseRev, revAfter: revision, write: true),
                project: url)
            baseRev = revision
            scene.rev = revision
            syncedScene = scene
            saveFailure = nil
            nextScan = .distantPast
            return .saved
        } catch {
            let message = String(describing: error)
            saveFailure = message
            return .failed(message)
        }
    }

    /// Save the in-memory draft separately, without replacing the other writer's work.
    @discardableResult func saveDraftCopy() -> Bool {
        do {
            let id = ProjectStore.recoveryPrefix + UUID().uuidString.lowercased()
            switch target {
            case .none: return false
            case .scene:
                var copy = scene
                copy.draft = true
                copy.id = id; copy.rev = 0; copy.name = (scene.name ?? scene.id) + " copy"
                let saved = try store.save(scene: copy, summary: "Save a copy", source: .editor)
                switchTo(saved)
            case .artboard(let pid, let aid):
                var copy = try store.thumbnail(pid)
                let i = try copy.index(of: aid)
                copy.artboards[i].update(from: scene)
                copy.id = id; copy.rev = 0; copy.name = (copy.name ?? pid) + " copy"
                let saved = try store.save(thumbnail: copy, summary: "Save a copy", source: .editor)
                open(
                    saved.artboards[i].asScene(thumbnail: id, rev: saved.rev),
                    target: .artboard(thumbnail: id, artboard: aid), rev: saved.rev)
            }
            saveFailure = nil
            project = effectiveProject()
            stamps.removeAll()
            poll()
            flash(
                scene.isDraft
                    ? "Saved a recovery draft. It’s excluded from all-scenes exports." : "Saved a separate copy")
            return true
        } catch { saveFailure = String(describing: error); return false }
    }

    func fileStamps() -> [String: Date] {
        var out = ["project.json": Self.modified(url.appendingPathComponent("project.json"))].compactMapValues { $0 }
        for (dir, prefix) in [("scenes", ""), ("thumbnails", "thumbnails/")] {
            let files = try? FileManager.default.contentsOfDirectory(
                at: url.appendingPathComponent(dir), includingPropertiesForKeys: [.contentModificationDateKey])
            for f in files ?? [] { out[prefix + f.lastPathComponent] = Self.modified(f) }
        }
        return out
    }

    private static func modified(_ f: URL) -> Date? {
        try? f.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate
    }

    func notedProjectWrite() { nextScan = .distantPast }

    func refreshActivity(force: Bool = false) { activityMonitor.refresh(project: url, force: force) }

    func poll(scheduled: Bool = false, force: Bool = false) {
        refreshActivity()
        guard savePending == nil, !inGesture, saveFailure == nil else { return }
        let time = Date()
        if scheduled && !force && time < retryReload { return }
        let dirs = ["project.json", "scenes", "thumbnails", ProjectLayout.exports].map {
            Self.modified(url.appendingPathComponent($0))
        }
        if scheduled && !force && dirs == directoryStamps && time < nextScan && reloadFailure == nil { return }
        nextScan = time.addingTimeInterval(5)
        defer { refreshExportStatus() }
        let now = fileStamps()
        guard force || now != stamps || reloadFailure != nil else { directoryStamps = dirs; return }
        do { try store.reload() } catch {
            reloadFailure = String(describing: error)
            retryReload = time.addingTimeInterval(2)
            return
        }
        reloadFailure = nil
        retryReload = .distantPast
        directoryStamps = dirs
        stamps = now
        libraryVersion += 1
        project = effectiveProject()
        discardStaleThemeHistory()
        switch target {
        case .none:
            let (s, t, rev) = EditorDocument.initialTarget(workspace, store: store)
            if t != .none { open(s, target: t, rev: rev) }
            return
        case .artboard(let pid, let aid):
            pollArtboard(pid, aid)
            return
        case .scene: break
        }
        if let disk = store.scenes[scene.id] {
            adoptExternalScene(disk)
        } else if let first = store.orderedScenes.first {
            switchTo(first)
        } else {
            open(EditorDocument.placeholderScene(), target: .none, rev: 0)
        }
    }

    private func pollArtboard(_ pid: String, _ aid: String) {
        guard let p = store.thumbnails[pid] else {
            let (s, t, rev) = EditorDocument.initialTarget(.thumbnail, store: store)
            open(s, target: t, rev: rev)
            return
        }
        guard let a = p.artboard(aid) else { open(thumbnail: pid); return }
        adoptExternalScene(a.asScene(thumbnail: pid, rev: p.rev))
    }

    private func adoptExternalScene(_ disk: Scene) {
        guard disk != syncedScene || disk.rev != baseRev else { return }
        var before = syncedScene
        before.rev = disk.rev
        // Another artboard or the page metadata can advance our revision without changing this board.
        let changed = before != disk
        if changed { recordSceneChange() }
        scene = disk; syncedScene = disk; baseRev = disk.rev
        guard changed else { return }
        reconcileSceneState()
        let diff = SceneDiff.diff(before, disk)
        flashLayers(Set(diff.added + diff.modified))
        let by = activity.last { $0.scene == disk.id && $0.revAfter == disk.rev }?.isAI == true ? "AI" : "disk"
        flash("Updated by \(by) · \(diff.summary)")
    }

    func reconcileSceneState() {
        let ids = Set(scene.nodes.map(\.id))
        if let selection, !selection.hasPrefix("@"), !ids.contains(selection) { self.selection = nil }
        multiSelection.formIntersection(ids)
        soloIds.formIntersection(ids)
        if let selectedSound {
            let exists = selectedSound == Self.sceneAudioId ? scene.audio != nil : scene.sound(selectedSound) != nil
            if !exists { self.selectedSound = nil }
        }
        if time > scene.duration { time = scene.duration }
        if let area = workArea, area.upperBound > scene.duration {
            workArea = area.lowerBound < scene.duration ? area.lowerBound...scene.duration : nil
        }
        reconcileSoundStudio()
    }

    func flashLayers(_ ids: Set<String>) {
        guard !ids.isEmpty else { return }
        flashIds = ids
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) { [weak self] in
            if self?.flashIds == ids { self?.flashIds = [] }
        }
    }

    func history() -> [ProjectStore.HistoryEntry] {
        switch target {
        case .scene(let id): return store.history(id)
        case .artboard(let pid, _): return store.thumbnailHistory(pid)
        case .none: return []
        }
    }

    func snapshotScene(_ rev: Int) -> Scene? {
        switch target {
        case .scene(let id): return store.snapshot(id, rev: rev)
        case .artboard(let pid, let aid):
            return store.thumbnailSnapshot(pid, rev: rev)?.artboard(aid)?.asScene(thumbnail: pid)
        case .none: return nil
        }
    }

    func restore(rev: Int) {
        guard let old = snapshotScene(rev) else { flash("Revision \(rev) is no longer kept"); return }
        edit { s in
            let r = s.rev; s = old; s.rev = r
        }
        guard saveNow().succeeded else { return }
        flash("Restored revision \(rev)")
    }

    func stateChanged() {
        stateWork?.cancel()
        let w = DispatchWorkItem { [weak self] in self?.writeState() }
        stateWork = w
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25, execute: w)
    }

    private func writeState() {
        let state: JSONValue = [
            "workspace": .string(workspace.rawValue),
            "scene": target.thumbnailId == nil && target != .none ? .string(scene.id) : .null,
            "thumbnail": target.thumbnailId.map { .string($0) } ?? .null,
            "artboard": target.artboardId.map { .string($0) } ?? .null,
            "selection": selection.map { .string($0) } ?? .null,
            "time": .number((time * 1000).rounded() / 1000), "playing": .bool(playing),
            "updated": .string(ISO8601DateFormatter().string(from: Date())),
        ]
        if let data = try? JSONEncoder().encode(state) {
            try? data.write(to: url.appendingPathComponent(".state.json"), options: .atomic)
        }
    }
}
