import ArclightCore
import Foundation

extension MCPServer {
    func validate(_ scene: Scene) throws {
        let issues = Validator.validate(scene, expr: try renderer().evaluator.expr)
        if !issues.isEmpty {
            var message = "not saved — fix these:\n" + issues.prefix(24).map { "- \($0)" }.joined(separator: "\n")
            if issues.count > 24 { message += "\n\(issues.count - 24) more validation issues." }
            if issues.contains(where: { $0.description.contains("should be a number, got null") }) {
                message +=
                    "\nA numeric sample is null. Check array bounds at the last key and finite values before serializing. Recompute affected samples and retry at the same revision."
            }
            throw ToolError(message)
        }
    }

    func saveValidated(_ scene: Scene, store s: ProjectStore, expectedRev: Int?, summary: String) throws -> Scene {
        try validate(scene)
        let saved = try s.save(scene: scene, expectedRev: expectedRev, summary: summary, source: .ai)
        invalidatePreview(saved)
        return saved
    }

    func applyReport(_ scene: Scene, changed: [String], store s: ProjectStore) -> String {
        var lines = [
            "saved \(scene.id) rev \(scene.rev) (\(scene.nodes.count) nodes, \(String(format: "%g", scene.duration))s)"
        ]
        let shown = changed.prefix(12).compactMap { scene.node($0) }
        lines += shown.map { "  " + Outline.node($0) }
        if changed.count > shown.count { lines.append("  … \(changed.count - shown.count) more") }
        let ev = Evaluator(theme: scene.theme(over: s.project.theme))
        var missing = Set<String>()
        for n in scene.nodes where n.type == "text" {
            let f = Doctor.fontName(of: n, evaluator: ev)
            if !f.isEmpty && !Fonts.exists(f) { missing.insert(f) }
        }
        if !missing.isEmpty {
            lines.append(
                "warning: font(s) not installed, using fallback: \(missing.sorted().joined(separator: ", ")) — see font_list"
            )
        }
        lines += SceneContinuity.hints(for: scene, in: s)
        let criticIssues = SceneCritic.analyze(
            scene, project: s.project, expr: (try? renderer().evaluator.expr) ?? ExprEngine(), assets: s.assetsURL)
        if !criticIssues.isEmpty {
            lines.append("checks (fix errors before finishing):")
            for issue in criticIssues.prefix(8) {
                lines.append("  - \(issue.line)")
            }
            if criticIssues.count > 8 {
                lines.append("  … \(criticIssues.count - 8) more")
            }
        }
        return lines.joined(separator: "\n")
    }

    func projectSummary(_ s: ProjectStore) -> String {
        let p = s.project
        var lines = [
            "project \(p.name)  \(p.size.map(String.init).joined(separator: "x"))@\(String(format: "%g", p.fps))  \(s.url.path)",
            "theme: " + compactJSON(p.theme),
        ]
        if let direction = p.audioDirection { lines.append("audioDirection " + compactJSON(direction)) }
        if let tracks = p.soundtrack { lines.append("soundtrack " + compactJSON(tracks)) }
        if let tail = p.soundTail { lines.append("soundTail " + Format.number(tail)) }
        if let notes = try? ProjectNotes.load(s.url) {
            lines.append(notes.isEmpty ? "notes: empty" : "notes: project_decision")
        }
        if let language = p.language {
            lines.append("Preview and export language: " + language + ". Source layers are shared by all languages.")
        }
        if let script = ProjectScript.read(s.url), !script.isEmpty {
            lines.append("Script · \(script.count) characters · script_get")
        } else if !chat, p.workspace != "thumbnail", p.soundtrack?.isEmpty != false, s.orderedThumbnails.isEmpty,
            s.draftScenes.isEmpty,
            s.orderedScenes.allSatisfy({ $0.nodes.isEmpty && $0.audio == nil && ($0.sounds ?? []).isEmpty })
        {
            lines.append(Guide.filmStart)
        }
        if let st = StyleLibrary.readProject(s.url) {
            let label = st.name.isEmpty ? st.id : st.name
            let refs = st.references.isEmpty ? "" : " (\(st.references.count) ref(s))"
            lines.append("style: \(label)\(refs) — see style_get")
        }
        if s.orderedScenes.isEmpty { lines.append("no scenes yet") }
        for sc in s.orderedScenes {
            let movies = sc.nodes.filter { node in
                guard node.type == "image", case .value(.string(let source)) = node.props["src"] else { return false }
                return MovieAsset.supports(URL(fileURLWithPath: source))
            }
            if !movies.isEmpty {
                lines.append(
                    "Movie layers in \(sc.id) · " + movies.map(\.id).joined(separator: ", ")
                        + ". Inspect frames over time. Preserve picture on sound-only edits.")
            }
            lines.append(
                "scene \(sc.id)  \(String(format: "%g", sc.duration))s  \(sc.nodes.count) nodes  rev \(sc.rev)  audio=\(sc.audio == nil ? 0 : 1)+\(sc.sounds?.count ?? 0) clips"
            )
        }
        let drafts = s.previewDrafts
        if !drafts.isEmpty {
            lines.append(
                "preview drafts (direction stages, excluded from export, keep unless the user explicitly requests deletion): "
                    + drafts.map(\.id).joined(separator: ", "))
        }
        let recovery = s.recoveryDrafts
        if !recovery.isEmpty {
            lines.append("recovery copies (keep during preview cleanup): " + recovery.map(\.id).joined(separator: ", "))
        }
        for pv in s.orderedThumbnails {
            lines.append(
                "thumbnail \(pv.id)  "
                    + pv.artboards.map { "\($0.id) \($0.width)x\($0.height)" }.joined(separator: ", ")
                    + "  rev \(pv.rev)" + (pv.theme.isDetached ? "  (own theme)" : ""))
        }
        return lines.joined(separator: "\n")
    }
}
