import ArclightCore
import Foundation

extension MCPServer {
    func isReadOnly(_ tool: String) -> Bool { tools.first { $0.name == tool }?.readOnly ?? false }

    static func sceneArg(_ tool: String, _ a: [String: JSONValue]) -> String? {
        if let s = a["scene"]?.string { return s }
        if tool == "scene_create" { return a["id"]?.string }
        return nil
    }

    static func describe(_ tool: String, _ a: [String: JSONValue]) -> String {
        func ids(_ o: [String: JSONValue]) -> String {
            if let n = o["node"]?.object?["id"]?.string { return n }
            if let i = o["id"]?.string { return i }
            if let l = o["ids"]?.array?.compactMap(\.string) { return l.joined(separator: ",") }
            return ""
        }
        switch tool {
        case "scene_apply":
            if let edits = a["edits"]?.array { return "edit \(edits.count) scenes" }
            let ops = a["ops"]?.array?.compactMap(\.object) ?? []
            let parts = ops.map { o -> String in
                let op = o["op"]?.string ?? "?"
                if op == "scene" { return "scene " + o.keys.filter { $0 != "op" }.sorted().joined(separator: ",") }
                let fields = o.keys.filter {
                    !["op", "id", "ids", "node", "before", "after", "index", "as"].contains($0)
                }.sorted()
                let target = ids(o) + (op == "duplicate" ? " → \(o["as"]?.string ?? "")" : "")
                return "\(op) \(target)"
                    + (op == "set" && !fields.isEmpty ? " (\(fields.prefix(4).joined(separator: ", ")))" : "")
            }
            return parts.prefix(6).joined(separator: "; ") + (parts.count > 6 ? "; +\(parts.count - 6) more" : "")
        case "scene_create":
            return "create scene \(a["id"]?.string ?? "?") with \(a["nodes"]?.array?.count ?? 0) layers"
        case "layout_check": return "check layout on every frame"
        case "scene_refit":
            let action = a["dryRun"]?.bool == true ? "preview refit" : "refit"
            return "\(action) of \(a["scene"]?.string ?? "?")"
        case "scene_get":
            if let i = a["ids"]?.array?.compactMap(\.string) { return "read layers " + i.joined(separator: ", ") }
            return a["full"]?.bool == true ? "read full scene" : "read scene outline"
        case "scene_delete":
            return a["drafts"]?.bool == true ? "delete drafts" : "delete scene \(a["scene"]?.string ?? "")"
        case "render_frames":
            if let shots = a["shots"]?.array { return "preview \(shots.count) shots" }
            if let focus = a["focus"]?.string { return "inspect \(focus)" }
            if a["region"] != nil { return "inspect region at native resolution" }
            let t = a["times"]?.doubles?.map { String(format: "%g", $0) }.joined(separator: ", ") ?? "4 frames"
            return "preview at t = \(t)"
        case "export":
            let sc = a["scenes"]?.array?.compactMap(\.string).joined(separator: ", ") ?? "all scenes"
            return "export \(sc) as \(a["format"]?.string ?? "mp4")"
        case "theme_set": return "theme " + (a["tokens"]?.object?.keys.sorted().joined(separator: ", ") ?? "")
        case "theme_apply": return "apply theme " + (a["preset"]?.string ?? "")
        case "style_get": return "read project visual style"
        case "style_set": return "update visual style " + (a["name"]?.string ?? "")
        case "style_presets": return "list saved visual styles"
        case "style_apply": return "apply visual style " + (a["style"]?.string ?? "")
        case "style_save": return "save visual style to library"
        case "style_delete": return "delete saved visual style " + (a["style"]?.string ?? "")
        case "project_update": return "project " + a.keys.sorted().joined(separator: ", ")
        case "project_open", "project_create":
            return (tool == "project_open" ? "open " : "create ")
                + URL(fileURLWithPath: a["path"]?.string ?? "").lastPathComponent
        case "history":
            if let r = a["revert_to"]?.double {
                return "revert \(a["scene"]?.string ?? "") to rev \(SafeNumber.describe(r))"
            }
            return "list history"
        case "project_decision": return "accessed project decisions"
        case "editor_state": return "read what you have open"
        case "template_list": return "list templates"
        case "symbol_list": return "list symbols"
        case "project_check": return "check project for problems"
        case "template_instantiate":
            return "new scene \(a["scene"]?.string ?? "") from template \(a["template"]?.string ?? "")"
        case "template_save": return "save scene \(a["scene"]?.string ?? "") as template \(a["id"]?.string ?? "")"
        case "note_list": return "read notes" + (a["status"]?.string.map { " (\($0))" } ?? "")
        case "note_resolve":
            return "resolve note \(a["id"]?.string ?? "?")" + (a["reply"]?.string.map { " — \($0)" } ?? "")
        case "project_get": return "read project summary"
        case "guide": return "read guide" + (a["topic"]?.string.map { " (\($0))" } ?? "")
        case "asset_list":
            if let images = a["preview"]?.array { return "preview \(images.count) project images" }
            return "list project assets"
        case "asset_import": return "import " + URL(fileURLWithPath: a["path"]?.string ?? "").lastPathComponent
        case "editor_frame": return "render editor frame"
        case "asset_write": return "write asset " + (a["name"]?.string ?? "")
        case "symbol_save": return "save symbol " + (a["pack"]?.string ?? "") + "/" + (a["id"]?.string ?? "")
        case "font_list": return "list fonts" + (a["query"]?.string.map { " “\($0)”" } ?? "")
        case "sound_search": return "search sounds “\(a["query"]?.string ?? "")”"
        case "sound_fit": return "fit sound to movement"
        case "sound_import": return "import sound \(a["sound"]?.string ?? "")"
        case "sound_sketch": return "compare two sound sketches"
        case "sound_phrase": return "score the movement"
        case "sound_morph": return "morph sound \(a["id"]?.string ?? "")"
        case "sound_bridge": return "bridge audio across \(a["cut"]?.string ?? "cut")"
        case "sound_score": return "compile score plan '\(a["id"]?.string ?? "score")'"
        case "sound_synth": return "make a \(a["preset"]?.string ?? "") sound"
        case "sound_generate":
            return "generate \(a["kind"]?.string ?? "sfx") “\((a["prompt"]?.string ?? "").prefix(60))”"
        case "voice_generate":
            return a["list"]?.bool == true ? "list voices" : "voiceover “\((a["text"]?.string ?? "").prefix(60))”"
        case "audio_listen": return "audition " + (a["scene"]?.string ?? a["take"]?.string ?? "audio")
        case "audio_analyze":
            return "measure \(a["sound"]?.string ?? a["src"]?.string ?? "scene audio")"
                + (a["markers"]?.string.map { " (\($0) markers)" } ?? "")
        case "audio_transcribe":
            return "get the words of \(a["sound"]?.string ?? a["src"]?.string ?? "the scene audio")"
        case "sound_notes":
            return a["add"] != nil || a["write"] != nil ? "note what the sound should be" : "read the sound notes"
        case "review_cut": return "review the edit of " + (a["scene"]?.string ?? "")
        case "read_page": return "read a web page"
        case "mix_check": return "check the mix of \(a["scene"]?.string ?? "")"
        default: return tool
        }
    }

    @discardableResult
    func log(_ tool: String, _ args: [String: JSONValue], sceneId: String?, before: Scene?, error: String?) -> Bool {
        lastCallFailed = error != nil
        guard let s = store else { return false }
        try? s.reload()
        let after = sceneId.flatMap { s.scenes[$0] }
        let changedScene = before?.rev != after?.rev
        let diff = changedScene && after != nil ? SceneDiff.diff(before, after!) : nil
        let write = !isReadOnly(tool) && (error == nil ? (changedScene || sceneId == nil) : false)
        var detail = compactJSON(JSONValue.object(args))
        if detail.count > 4000 { detail = String(detail.prefix(4000)) + "…" }
        ActivityLog.append(
            ActivityEntry(
                source: .ai, tool: tool, scene: sceneId, summary: MCPServer.describe(tool, args),
                changed: diff?.all.isEmpty == false ? diff?.all : nil,
                revBefore: before?.rev, revAfter: after?.rev, ok: error == nil, error: error, write: write,
                detail: detail,
                agent: presence.client.map(AgentPresence.displayName)), project: s.url)
        return write
    }
}
