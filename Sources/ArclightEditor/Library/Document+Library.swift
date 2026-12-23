import AppKit
import ArclightCore
import Foundation

extension EditorDocument {
    func addTokens(for t: Template) {
        let missing = LibraryModel.missingTokens(t, in: store.project)
        guard !missing.isEmpty else { return }
        var p = store.project
        for (k, v) in missing { p.theme[k] = v }
        try? store.update(project: p)
        refreshProject()
    }

    var projectCanvas: (Int, Int) { (project.size.first ?? 1920, project.size.count > 1 ? project.size[1] : 1080) }

    func newScene(from t: Template, params: [String: JSONValue]) {
        guard saveNow().succeeded else { return }
        let id = Naming.unique(LibraryModel.prefix(for: t)) { store.scenes[$0] != nil }
        do {
            addTokens(for: t)
            var s = try Templates.instantiate(t, params: params, sceneId: id, canvas: projectCanvas)
            s.rev = 0
            let saved = try store.save(scene: s, summary: "template \(t.id)", source: .editor)
            ActivityLog.append(
                ActivityEntry(
                    source: .editor, tool: "template", scene: saved.id, summary: "new scene from template \(t.name)",
                    changed: saved.nodes.map(\.id), revBefore: nil, revAfter: saved.rev, write: true), project: url)
            refreshProject()
            open(scene: saved.id)
            flash("New scene from \(t.name)")
        } catch { flash("\(error)") }
    }

    func insertTemplate(_ t: Template, params: [String: JSONValue]) {
        do {
            addTokens(for: t)
            let (cw, ch) = project.size(for: scene)
            let src = try Templates.instantiate(t, params: params, sceneId: "insert", canvas: (cw, ch))
            let r = LibraryModel.insert(src, into: scene, prefix: LibraryModel.prefix(for: t))
            edit { $0 = r.scene }
            selection = r.ids.last
            multiSelection = []
            flash("Inserted \(t.name) · \(r.ids.count) layers")
        } catch { flash("\(error)") }
    }

    func addRepeater(symbol: String) {
        addNode(
            "repeater",
            props: [
                "x": 960, "y": 830, "z": 1500, "cols": 16, "rows": 10, "spacing": 110, "jitter": 0.15,
                "items": [["symbol": .string(symbol), "height": 100]],
            ])
        if scene.camera == nil {
            edit { $0.camera = .value(["position": [760, 60, -380], "target": [1000, 830, 1500], "fov": 40]) }
        }
    }

    func addSymbolLayer(_ symbol: String) {
        let (cw, ch) = project.size(for: scene)
        let name = symbol.split(separator: "/").last.map(String.init) ?? "symbol"
        addNode(
            "symbol",
            props: [
                "symbol": .string(symbol), "size": .number((Double(min(cw, ch)) * 0.3).rounded()),
                "x": .number(Double(cw) / 2), "y": .number(Double(ch) / 2), "fill": "$fg",
            ], idBase: name)
    }

    var selectedRepeater: String? {
        guard let id = selection, scene.node(id)?.type == "repeater" else { return nil }
        return id
    }

    func useSymbolInSelectedRepeater(_ symbol: String) {
        guard let id = selectedRepeater else { addSymbolLayer(symbol); return }
        edit { s in
            guard let i = s.nodes.firstIndex(where: { $0.id == id }) else { return }
            var items: [JSONValue] = []
            if case .value(let v)? = s.nodes[i].props["items"], let a = v.array { items = a }
            items.append(["symbol": .string(symbol), "height": 100])
            s.nodes[i].props["items"] = .value(.array(items))
        }
        flash("Added \(symbol) to \(id)")
    }

    func addImageLayer(_ name: String) {
        let (cw, ch) = project.size(for: scene)
        addNode(
            "image",
            props: [
                "src": .string(name), "x": .number(Double(cw) / 2), "y": .number(Double(ch) / 2),
                "width": .number(Double(cw) / 2),
            ])
    }

    func useAsSceneAudio(_ name: String) {
        edit { s in
            var a = s.audio ?? AudioRef(src: name)
            a.src = name
            s.audio = a
        }
        flash("Scene audio: \(name)")
    }

    func importAssetsWithPanel() {
        let urls = FilePicker.files(
            multiple: true,
            message: "Video, images and audio go to assets/, fonts to fonts/, symbol packs (.json) to symbols/"
        )
        if !urls.isEmpty { importAssets(urls) }
    }

    func importAssets(_ urls: [URL]) {
        var done = 0, failed: [String] = []
        for u in urls {
            do { try LibraryModel.importFile(u, into: url); done += 1 } catch { failed.append(u.lastPathComponent) }
        }
        libraryVersion += 1
        if done > 0 { assetImportCount += 1 }
        if failed.isEmpty {
            flash("Imported \(done) file\(done == 1 ? "" : "s")")
        } else {
            flash("Imported \(done), skipped \(failed.joined(separator: ", "))")
        }
    }

    func deleteTemplate(_ f: LibraryModel.TemplateFile) {
        let a = NSAlert()
        a.messageText = "Delete template “\(f.template.name)”?"
        a.informativeText =
            f.scope == .user ? "It is removed from all projects (moved to the Trash)." : "It is moved to the Trash."
        a.addButton(withTitle: "Delete"); a.addButton(withTitle: "Cancel")
        guard a.runModal() == .alertFirstButtonReturn else { return }
        do {
            try FileManager.default.trashItem(at: f.url, resultingItemURL: nil); libraryVersion += 1;
            flash("Deleted template \(f.template.id)")
        } catch { flash("\(error)") }
    }

    func saveTemplate(
        from s: Scene, id: String, name: String, description: String?, category: String?,
        scope: Templates.Scope, picks: [LibraryModel.ParamCandidate]
    ) -> Bool {
        if s.id == scene.id && !saveNow().succeeded { return false }
        do {
            let t = try LibraryModel.makeTemplate(
                from: s, id: id, name: name, description: description, category: category, picks: picks)
            _ = try Templates.save(t, scope: scope, project: url)
            libraryVersion += 1
            flash("Saved template \(t.name)\(scope == .user ? " (all projects)" : "")")
            return true
        } catch { flash("\(error)"); return false }
    }
}
