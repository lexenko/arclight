import ArclightCore
import Foundation
import SwiftUI

enum Workspace: String, CaseIterable, Identifiable {
    case motion, thumbnail
    var id: String { rawValue }
    var title: String { self == .motion ? "Motion" : "Thumbnails (Preview)" }
    var symbol: String { self == .motion ? "film" : "photo.on.rectangle" }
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

extension EditorDocument {
    static let placeholderSceneId = "~none"

    static func starterThumbnail(id: String, name: String? = nil) -> Thumbnail {
        var a = Artboard(id: "a", name: "A")
        a.background = .value("$bg")
        return Thumbnail(id: id, name: name ?? "Thumbnail", artboards: [a])
    }

    static func placeholderScene() -> Scene { Scene(id: placeholderSceneId, duration: 5) }

    static func initialTarget(_ ws: Workspace, store st: ProjectStore) -> (Scene, EditTarget, Int) {
        switch ws {
        case .motion:
            if let s = st.orderedScenes.first { return (s, .scene(s.id), s.rev) }
        case .thumbnail:
            if let p = st.orderedThumbnails.first, let a = p.artboards.first {
                return (a.asScene(thumbnail: p.id, rev: p.rev), .artboard(thumbnail: p.id, artboard: a.id), p.rev)
            }
        }
        return (placeholderScene(), .none, 0)
    }

    var isThumbnail: Bool { workspace == .thumbnail }
    var isEmptyWorkspace: Bool { target == .none }

    var openThumbnail: Thumbnail? { target.thumbnailId.flatMap { store.thumbnails[$0] } }

    var thumbnails: [Thumbnail] { store.orderedThumbnails }

    func effectiveProject() -> Project {
        if let p = openThumbnail { return store.project.rendering(p) }
        return store.project
    }

    var themeIsDetached: Bool { openThumbnail?.theme.isDetached ?? false }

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
            let (s, target, rev) = returnTarget(ws)
            open(s, target: target, rev: rev)
        }
    }

    private func returnTarget(_ ws: Workspace) -> (Scene, EditTarget, Int) {
        switch lastTargets[ws] {
        case .scene(let id)?:
            if let s = store.scenes[id], !s.isDraft { return (s, .scene(id), s.rev) }
        case .artboard(let pid, let aid)?:
            if let p = store.thumbnails[pid], let a = p.artboard(aid) {
                return (a.asScene(thumbnail: pid, rev: p.rev), .artboard(thumbnail: pid, artboard: aid), p.rev)
            }
        default: break
        }
        return EditorDocument.initialTarget(ws, store: store)
    }

    func open(_ s: Scene, target t: EditTarget, rev: Int) {
        target = t
        switchTo(s)
        baseRev = rev
        project = effectiveProject()
        stateChanged()
    }

    func open(thumbnail id: String, artboard: String? = nil) {
        guard saveNow().succeeded else { return }
        guard let p = store.thumbnails[id], let a = p.artboard(artboard) ?? p.artboards.first else { return }
        open(a.asScene(thumbnail: p.id, rev: p.rev), target: .artboard(thumbnail: p.id, artboard: a.id), rev: p.rev)
    }

    func open(sceneOrArtboard id: String) -> Bool {
        guard saveNow().succeeded else { return false }
        if let r = id.range(of: "~") {
            let p = String(id[..<r.lowerBound]), a = String(id[r.upperBound...])
            guard store.thumbnails[p]?.artboard(a) != nil else { return false }
            if workspace != .thumbnail { workspace = .thumbnail }
            open(thumbnail: p, artboard: a)
            return true
        }
        guard store.scenes[id] != nil else { return false }
        if workspace != .motion { workspace = .motion }
        open(scene: id)
        return true
    }

    func newThumbnail() {
        guard saveNow().succeeded else { return }
        var k = store.thumbnails.count + 1
        while store.thumbnails["thumbnail-\(k)"] != nil { k += 1 }
        let p = EditorDocument.starterThumbnail(id: "thumbnail-\(k)", name: "Thumbnail \(k)")
        do {
            let saved = try store.save(thumbnail: p, summary: "create", source: .editor)
            refreshProject()
            if workspace != .thumbnail { workspace = .thumbnail }
            open(thumbnail: saved.id)
        } catch { flash(String(describing: error)) }
    }

    @discardableResult
    func applyPage(_ id: String, _ ops: [JSONValue], summary: String? = nil, reopen: String? = nil) -> Bool {
        guard saveNow().succeeded else { return false }
        guard let p = store.thumbnails[id] else { return false }
        do {
            let r = try ThumbnailOps.apply(ops, to: p)
            let saved = try store.save(
                thumbnail: r.thumbnail, expectedRev: p.rev, summary: summary ?? r.summary, source: .editor)
            ActivityLog.append(
                ActivityEntry(
                    source: .editor, tool: "edit", scene: nil, summary: "\(saved.id): \(summary ?? r.summary)",
                    changed: r.changed, revBefore: p.rev, revAfter: saved.rev, write: true), project: url)
            refreshProject()
            if target.thumbnailId == id, reopen == nil,
                saved.artboard(target.artboardId)?.asScene(thumbnail: id, rev: baseRev) == syncedScene
            {
                // A page-only edit should preserve the active board's selection and undo history.
                baseRev = saved.rev; scene.rev = saved.rev; syncedScene = scene
            } else if target.thumbnailId == id || reopen != nil {
                let want = reopen ?? target.artboardId
                open(thumbnail: id, artboard: saved.artboard(want) != nil ? want : nil)
            }
            return true
        } catch {
            flash("\(error)")
            return false
        }
    }

    func addArtboard(preset: ArtboardPresets.Preset, to id: String? = nil) {
        guard let pid = id ?? target.thumbnailId, let p = store.thumbnails[pid] else { return }
        let aid = p.uniqueArtboardId(preset.id)
        applyPage(
            pid,
            [
                [
                    "op": "artboard_add", "id": .string(aid),
                    "name": .string(preset.title.components(separatedBy: " · ")[0]),
                    "size": .array(preset.size.map { .number(Double($0)) }),
                ]
            ],
            summary: "add artboard \(aid)", reopen: aid)
    }

    func duplicateArtboard(_ aid: String, in pid: String) {
        guard let p = store.thumbnails[pid], let a = p.artboard(aid) else { return }
        let letters = (66...90).compactMap { UnicodeScalar($0).map { String(Character($0)) } }
        let used = Set(p.artboards.compactMap(\.name))
        let name = letters.first { !used.contains($0) } ?? ((a.name ?? aid) + " copy")
        let newId = p.uniqueArtboardId(name.lowercased().replacingOccurrences(of: " ", with: "-"))
        applyPage(
            pid, [["op": "artboard_duplicate", "id": .string(aid), "as": .string(newId), "name": .string(name)]],
            summary: "variant \(newId) of \(aid)", reopen: newId)
    }

    func deleteArtboard(_ aid: String, in pid: String) {
        guard let p = store.thumbnails[pid] else { return }
        guard p.artboards.count > 1 else {
            flash("A thumbnail needs at least one artboard — delete the thumbnail instead"); return
        }
        applyPage(pid, [["op": "artboard_remove", "id": .string(aid)]], summary: "remove artboard \(aid)")
    }

    func renameArtboard(_ aid: String, in pid: String, _ name: String) {
        if target == .artboard(thumbnail: pid, artboard: aid) {
            edit { $0.name = name.isEmpty ? nil : name }; saveNow(); return
        }
        applyPage(pid, [["op": "artboard_set", "id": .string(aid), "name": name.isEmpty ? .null : .string(name)]])
    }

    func renameThumbnail(_ pid: String, _ name: String) {
        applyPage(pid, [["op": "thumbnail", "name": name.isEmpty ? .null : .string(name)]], summary: "rename")
    }

    func duplicateThumbnail(_ pid: String) {
        guard saveNow().succeeded else { return }
        guard var p = store.thumbnails[pid] else { return }
        var k = 2
        while store.thumbnails["\(pid)-\(k)"] != nil { k += 1 }
        p.id = "\(pid)-\(k)"; p.rev = 0; p.name = (p.name ?? pid) + " copy"
        do {
            let saved = try store.save(thumbnail: p, summary: "duplicate", source: .editor)
            refreshProject(); open(thumbnail: saved.id)
        } catch { flash(String(describing: error)) }
    }

    func deleteThumbnail(_ pid: String) {
        guard saveNow().succeeded else { return }
        do { try store.deleteThumbnail(pid) } catch { flash(String(describing: error)); return }
        themeHistories[.detached(pid)] = nil
        refreshProject()
        if target.thumbnailId == pid {
            let (s, t, rev) = EditorDocument.initialTarget(.thumbnail, store: store)
            open(s, target: t, rev: rev)
        }
    }

    func detachTheme() {
        guard let p = openThumbnail, !p.theme.isDetached else { return }
        guard
            applyPage(
                p.id, [["op": "thumbnail", "theme": ["detached": true, "tokens": .object(store.project.theme)]]],
                summary: "detach theme")
        else { return }
        themeHistories[.detached(p.id)] = nil
        flash("This thumbnail now has its own theme")
    }

    func relinkTheme() {
        guard let p = openThumbnail, p.theme.isDetached else { return }
        guard applyPage(p.id, [["op": "thumbnail", "theme": "project"]], summary: "link theme to project") else {
            return
        }
        themeHistories[.detached(p.id)] = nil
        flash("Theme linked to the project again")
    }

    func newArtboard(from t: Template, params: [String: JSONValue]) {
        guard saveNow().succeeded else { return }
        do {
            addTokens(for: t)
            var p: ArclightCore.Thumbnail
            if let open = openThumbnail {
                p = open
            } else {
                var k = store.thumbnails.count + 1
                while store.thumbnails["thumbnail-\(k)"] != nil { k += 1 }
                p = ArclightCore.Thumbnail(id: "thumbnail-\(k)", name: t.name)
            }
            let aid = p.uniqueArtboardId(String(t.id.replacingOccurrences(of: "thumb-", with: "").prefix(24)))
            var a = try Templates.instantiateArtboard(t, params: params, artboardId: aid, store: store)
            (a.x, a.y) = p.nextArtboardOrigin()
            p.artboards.append(a)
            let saved = try store.save(thumbnail: p, summary: "template \(t.id)", source: .editor)
            refreshProject()
            if workspace != .thumbnail { workspace = .thumbnail }
            open(thumbnail: saved.id, artboard: aid)
            libraryVersion += 1
            flash("New artboard from \(t.name)")
        } catch { flash("\(error)") }
    }

    func makeVariants(_ axis: ThumbnailVariants.Axis, count: Int = 2) {
        guard saveNow().succeeded else { return }
        guard let p = openThumbnail, let aid = target.artboardId else { return }
        do {
            let (np, ids) = try ThumbnailVariants.makeAuto(axis, count: count, of: aid, in: p)
            _ = try store.save(
                thumbnail: np, expectedRev: p.rev, summary: "variants (\(axis.rawValue)) of \(aid)", source: .editor)
            refreshProject()
            open(thumbnail: p.id, artboard: aid)
            postBoard(.fitAll)
            flash("Added \(ids.count) \(axis.rawValue) variants — export the page to get the set")
        } catch { flash("\(error)") }
    }

    @discardableResult func placeBackground(asset: String) -> Bool {
        let w = canvasSize.width, h = canvasSize.height
        let id = SceneOps.uniqueId("frame", in: scene)
        guard
            apply([
                [
                    "op": "add", "index": 0,
                    "node": [
                        "id": .string(id), "type": "image", "src": .string(asset), "x": .number(w / 2),
                        "y": .number(h / 2),
                        "width": .number(w), "height": .number(h), "fit": "cover",
                    ],
                ]
            ])
        else { return false }
        selection = id
        return true
    }

    func frameFromVideo() {
        guard let url = FilePicker.files([.movie]).first else { return }
        runAssetJob("Finding the best frame…") { _, _, st in
            guard let first = try await FrameExtractor.best(video: url, count: 1, store: st).first else {
                throw ImageAIError.failed("No frame found in the video")
            }
            return (first.asset, first)
        } apply: { doc, frame in
            guard doc.placeBackground(asset: frame.asset), doc.saveNow().succeeded else { return }
            doc.flash("Frame at \(fmt(frame.time)) s")
        }
    }

    func snapshotScene(_ id: String) {
        guard let s = store.scenes[id] else { return }
        do {
            let r = try Renderer()
            let f = try FrameExtractor.snapshot(scene: s, time: nil, project: store.project, store: store, renderer: r)
            placeBackground(asset: f.asset)
        } catch { flash("\(error)") }
    }

    func addReference(_ source: String) {
        guard openThumbnail != nil else { return }
        runAssetJob("Adding reference…") { _, _, st in
            let name: String
            if let yt = ReferenceAnalyzer.youtubeID(source) {
                let data = try await ReferenceAnalyzer.fetchYouTubeThumbnail(yt)
                name = try AssetWriter.writeImage(data, name: "ref-\(yt).jpg", to: st).src
            } else {
                name = try st.importAsset(from: URL(fileURLWithPath: source))
            }
            return (name, name)
        } apply: { doc, name in
            guard let page = doc.openThumbnail else { return }
            let refs = (page.references ?? []).filter { $0 != name } + [name]
            doc.applyPage(
                page.id, [["op": "thumbnail", "references": .array(refs.map { .string($0) })]],
                summary: "reference \(name)")
        }
    }

    func removeReference(_ name: String) {
        guard let p = openThumbnail else { return }
        let refs = (p.references ?? []).filter { $0 != name }
        applyPage(
            p.id, [["op": "thumbnail", "references": .array(refs.map { .string($0) })]], summary: "remove reference")
    }

    func applyPalette(_ r: ReferenceAnalyzer.Report) {
        let cols = r.palette.compactMap { c in RGBA.parse(.string(c)).map { (c, ReferenceAnalyzer.luminance($0)) } }
        guard let dark = cols.min(by: { $0.1 < $1.1 }), let light = cols.max(by: { $0.1 < $1.1 }) else { return }
        func sat(_ hex: String) -> Double {
            guard let c = RGBA.parse(.string(hex)) else { return 0 }
            return max(c.r, c.g, c.b) - min(c.r, c.g, c.b)
        }
        let accent = r.palette.filter { $0 != dark.0 && $0 != light.0 }.max { sat($0) < sat($1) } ?? light.0
        if !themeIsDetached { detachTheme() }
        guard themeIsDetached else { return }
        var t = project.theme
        t["bg"] = .string(dark.0); t["fg"] = .string(light.0); t["accent"] = .string(accent)
        if replaceTheme(t) { flash("This page now uses the reference's colours (its own theme)") }
    }
}
