import ArclightCore
import Foundation

extension MCPServer {
    func editorTools() -> [Tool] {
        [
            editorStateTool(),
            noteListTool(),
            noteResolveTool(),
            historyTool(),
        ] + scriptTools()
    }

    private func editorStateTool() -> Tool {
        Tool(
            name: "editor_state",
            description: "Check if editor GUI is open, current scene/selection/playhead, and open user notes.",
            schema: schema([:]), readOnly: true
        ) { [unowned self] _ in
            let s = try requireStore()
            let watching = Presence.editorHasOpen(s.url)
            var lines = [
                watching
                    ? "editor: open in Arclight — the user sees your changes live"
                    : "editor: not open in Arclight — the user can't see changes live (they can open it with: arclight open \"\(s.url.path)\")"
            ]
            let f = s.url.appendingPathComponent(".state.json")
            guard let data = try? Data(contentsOf: f),
                let st = try? JSONDecoder().decode(JSONValue.self, from: data)
            else {
                lines.append("no editor state yet: the editor has never opened this project")
                return text(lines.joined(separator: "\n"))
            }
            // ProjectStore.scene(nil) defaults to the first motion scene, which can have
            // the same layer IDs as the selected artboard.
            let workspace = st["workspace"]?.string
            let target: String
            let selectedScene: Scene?
            if workspace == "thumbnail", let pageID = st["thumbnail"]?.string, let boardID = st["artboard"]?.string,
                let page = s.thumbnails[pageID], let board = page.artboard(boardID)
            {
                target = "thumbnail: \(pageID)  artboard: \(boardID)"
                selectedScene = board.asScene(thumbnail: pageID, rev: page.rev)
            } else if workspace == "motion" || workspace == nil, let id = st["scene"]?.string, let scene = s.scenes[id]
            {
                target = "scene: \(id)"
                selectedScene = scene
            } else {
                target = "no available editor target"
                selectedScene = nil
            }
            lines.append(
                "\(target)  time: \(st["time"]?.double.map { String(format: "%g", $0) } ?? "0")s"
                    + "  playing: \(st["playing"]?.bool ?? false)  updated: \(st["updated"]?.string ?? "?")"
                    + (watching ? "" : " (last session)"))
            if let sel = st["selection"]?.string, let sc = selectedScene, let n = sc.node(sel) {
                let local = (st["time"]?.double ?? 0) - (n.start ?? 0)
                lines.append("selected (local t=\(String(format: "%g", local))s, rev \(sc.rev)): " + compactJSON(n))
            } else {
                lines.append("nothing selected")
            }
            let open = Notes.load(project: s.url).filter(\.isOpen)
            if !open.isEmpty {
                lines.append("open notes from the user (address them, then note_resolve):")
                lines += open.map { "  " + Notes.describe($0) }
            }
            return text(lines.joined(separator: "\n"))
        }
    }

    private func noteListTool() -> Tool {
        Tool(
            name: "note_list",
            description: "List user notes pinned to scenes/layers.",
            schema: schema([
                "status": prop("string", nil, extra: ["enum": ["open", "resolved", "all"]])
            ]), readOnly: true
        ) { [unowned self] a in
            let s = try requireStore()
            let status = a["status"]?.string ?? "open"
            let all = Notes.load(project: s.url)
            let shown = status == "all" ? all : all.filter { status == "resolved" ? !$0.isOpen : $0.isOpen }
            if shown.isEmpty { return text(status == "all" ? "no notes" : "no \(status) notes") }
            return text(shown.map(Notes.describe).joined(separator: "\n"))
        }
    }

    private func noteResolveTool() -> Tool {
        Tool(
            name: "note_resolve",
            description: "Mark a user note resolved with an optional short reply.",
            schema: schema(
                ["id": prop("string"), "reply": prop("string")], required: ["id"])
        ) { [unowned self] a in
            let s = try requireStore()
            let n = try Notes.resolve(try a.str("id"), reply: a["reply"]?.string, project: s.url)
            return text("resolved " + Notes.describe(n))
        }
    }

    private func historyTool() -> Tool {
        Tool(
            name: "history",
            description: "List recent project revisions or pass scene/thumbnail to list or restore one.",
            schema: schema(
                [
                    "scene": prop("string"),
                    "thumbnail": prop("string"),
                    "revert_to": prop("integer"),
                    "limit": prop("integer", "15"),
                ])
        ) { [unowned self] a in
            let s = try requireStore()
            if let pid = a["thumbnail"]?.string {
                _ = try s.thumbnail(pid)
                if let r = a["revert_to"]?.double {
                    let rev = try SafeNumber.int(r, "revert_to", in: 0...SafeNumber.maxCount)
                    let saved = try s.revertThumbnail(pid, to: rev, source: .ai)
                    return text("restored rev \(rev) as rev \(saved.rev)\n" + thumbnailOutline(saved, store: s))
                }
                let limit = try SafeNumber.int(a["limit"]?.double ?? 15, "limit", in: 0...SafeNumber.maxCount)
                return text(
                    s.thumbnailHistory(pid).suffix(limit).map { "rev \($0.rev)  \($0.time)  \($0.summary)" }
                        .joined(separator: "\n"))
            }
            if a["scene"] == nil && a["revert_to"] == nil {
                let limit = try SafeNumber.int(a["limit"]?.double ?? 15, "limit", in: 0...SafeNumber.maxCount)
                var entries = [(String, ProjectStore.HistoryEntry)]()
                for sc in s.orderedScenes {
                    entries += s.history(sc.id).suffix(limit).map { (sc.id, $0) }
                }
                return text(
                    entries.sorted { $0.1.time > $1.1.time }.prefix(limit).map { id, rev in
                        "\(id) rev \(rev.rev)  \(rev.time)  \(rev.summary)"
                    }.joined(separator: "\n"))
            }
            let id = try a.str("scene")
            if let r = a["revert_to"]?.double {
                let rev = try SafeNumber.int(r, "revert_to", in: 0...SafeNumber.maxCount)
                let saved = try s.revert(id, to: rev, source: .ai)
                if chat && saved.isDraft { draftReviews[saved.id] = DraftReview(revision: saved.rev) }
                return text(
                    "restored rev \(rev) as rev \(saved.rev)\n" + Outline.scene(saved, project: s.project))
            }
            let limit = try SafeNumber.int(a["limit"]?.double ?? 15, "limit", in: 0...SafeNumber.maxCount)
            let entries = s.history(id).suffix(limit)
            return text(entries.map { "rev \($0.rev)  \($0.time)  \($0.summary)" }.joined(separator: "\n"))
        }
    }
}
