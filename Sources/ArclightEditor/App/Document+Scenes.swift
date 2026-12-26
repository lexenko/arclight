import ArclightCore
import Foundation

extension EditorDocument {

    var scenes: [Scene] {
        guard case .scene(let open) = target else { return store.orderedScenes }
        return store.orderedScenes.map { $0.id == open ? scene : $0 }
    }

    func open(scene id: String) {
        guard saveNow().succeeded else { return }
        guard let s = store.scenes[id] else { return }
        switchTo(s)
    }

    func switchTo(_ s: Scene) {
        resetMoment()
        savePending?.cancel(); savePending = nil
        if !s.id.contains("~") { target = .scene(s.id); project = store.project }
        scene = s; syncedScene = s; baseRev = s.rev
        undoStack.removeAll(); redoStack.removeAll()
        timelineUI.selectedKeys = []
        timelineUI.focused = false
        selection = nil; selectedSound = nil; multiSelection = []; soloIds = []; workArea = nil; flashIds = []
        marquee = nil; aiPrompt = nil
        resetSoundStudioForTarget()
        playing = false; time = 0
        zoomToFit(animated: false)
    }

    var recoveryDrafts: [Scene] { store.recoveryDrafts }

    func includeRecoveryDraft(_ id: String) {
        guard saveNow().succeeded, var draft = recoveryDrafts.first(where: { $0.id == id }) else { return }
        draft.draft = nil
        do {
            let saved = try store.save(
                scene: draft, expectedRev: draft.rev, summary: "Include recovered scene", source: .editor)
            refreshProject()
            switchTo(saved)
            flash("Recovered scene added to all-scenes exports.")
        } catch { flash(String(describing: error)) }
    }

    func newScene() {
        guard saveNow().succeeded else { return }
        if workspace != .motion { workspace = .motion }
        var k = store.scenes.count + 1
        while store.scenes["scene-\(k)"] != nil { k += 1 }
        var s = Scene(id: "scene-\(k)", duration: 5)
        s.name = "Scene \(k)"
        s.background = .value("$bg")
        do {
            let saved = try store.save(scene: s, summary: "create", source: .editor)
            refreshProject(); open(scene: saved.id)
        } catch { flash(String(describing: error)) }
    }

    func duplicateScene(_ id: String) {
        guard saveNow().succeeded else { return }
        guard var s = store.scenes[id] else { return }
        var k = 2
        while store.scenes["\(id)-\(k)"] != nil { k += 1 }
        s.id = "\(id)-\(k)"; s.rev = 0; s.name = (s.name ?? id) + " copy"
        do {
            let saved = try store.save(scene: s, summary: "duplicate", source: .editor)
            refreshProject(); open(scene: saved.id)
        } catch { flash(String(describing: error)) }
    }

    func deleteScene(_ id: String) {
        guard store.orderedScenes.count > 1 else { flash("A project needs at least one active scene"); return }
        guard saveNow().succeeded else { return }
        do { try store.deleteScene(id) } catch { flash(String(describing: error)); return }
        refreshProject()
        if id == scene.id, let first = store.orderedScenes.first { switchTo(first) }
    }

    func moveScene(_ id: String, to index: Int) {
        var order = store.orderedScenes.map(\.id)
        guard let from = order.firstIndex(of: id) else { return }
        let to = max(0, min(index, order.count))
        guard to != from, to != from + 1 else { return }
        order.remove(at: from)
        order.insert(id, at: to > from ? to - 1 : to)
        var p = store.project
        var next = order.makeIterator()
        p.scenes = p.scenes.map { sid in
            guard let sc = store.scenes[sid], !sc.isDraft else { return sid }
            return next.next() ?? sid
        }
        do { try store.update(project: p) } catch { flash(String(describing: error)); return }
        refreshProject()
    }

    func refreshProject() { project = effectiveProject(); nextScan = .distantPast }

    struct CanvasPreset: Hashable { let name: String; let w: Int; let h: Int }
    static let presets = [
        CanvasPreset(name: "Landscape 16:9 · 1080p", w: 1920, h: 1080),
        CanvasPreset(name: "Landscape 16:9 · 4K", w: 3840, h: 2160),
        CanvasPreset(name: "Landscape 16:9 · 720p", w: 1280, h: 720),
        CanvasPreset(name: "Vertical 9:16 · Shorts / Reels / TikTok", w: 1080, h: 1920),
        CanvasPreset(name: "Square 1:1", w: 1080, h: 1080),
        CanvasPreset(name: "Portrait 4:5 · feed", w: 1080, h: 1350),
        CanvasPreset(name: "Cinema 2.39:1", w: 1920, h: 804),
    ]
    static let frameRates: [Double] = [23.976, 24, 25, 29.97, 30, 50, 60]

    func setProjectCanvas(width: Int, height: Int) {
        guard width >= 16, height >= 16 else { return }
        var p = store.project
        p.size = [width, height]
        do { try store.update(project: p) } catch { flash(String(describing: error)); return }
        refreshProject()
        flash("Canvas \(width)×\(height)")
    }

    func setProjectFPS(_ f: Double) {
        guard f > 0 else { return }
        var p = store.project
        p.fps = f
        do { try store.update(project: p) } catch { flash(String(describing: error)); return }
        refreshProject()
    }

    func setSceneCanvas(_ size: [Int]?) { edit { $0.size = size } }

    func renameProject(_ name: String) {
        let n = name.trimmingCharacters(in: .whitespaces)
        guard !n.isEmpty, n != project.name else { return }
        var p = store.project
        p.name = n
        do { try store.update(project: p) } catch { flash(String(describing: error)); return }
        refreshProject()
    }

    func renameScene(_ id: String, _ name: String) {
        if id == scene.id { edit { $0.name = name.isEmpty ? nil : name }; saveNow(); return }
        guard var s = store.scenes[id] else { return }
        s.name = name.isEmpty ? nil : name
        do { try store.save(scene: s, summary: "rename", source: .editor) } catch {
            flash(String(describing: error)); return
        }
        refreshProject()
    }
}

extension EditorDocument.CanvasPreset {
    var title: String { Self.known[[w, h]]?.0 ?? name.components(separatedBy: " · ").first ?? name }

    var subtitle: String {
        if let s = Self.known[[w, h]]?.1 { return s }
        let parts = name.components(separatedBy: " · ")
        return parts.count > 1 ? parts.dropFirst().joined(separator: " · ") : ""
    }

    private static let known: [[Int]: (String, String)] = [
        [1920, 1080]: ("HD 1080p", "16:9"),
        [3840, 2160]: ("4K UHD", "16:9"),
        [1280, 720]: ("HD 720p", "16:9"),
        [1080, 1920]: ("Vertical", "9:16 · Shorts, Reels, TikTok"),
        [1080, 1080]: ("Square", "1:1"),
        [1080, 1350]: ("Portrait", "4:5 · feed posts"),
        [1920, 804]: ("Cinema", "2.39:1 widescreen"),
    ]
}
