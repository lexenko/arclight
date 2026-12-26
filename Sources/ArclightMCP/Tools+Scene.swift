import ArclightCore
import Foundation

extension MCPServer {
    func sceneTools() -> [Tool] {
        [
            sceneCreateTool(),
            sceneGetTool(),
            sceneApplyTool(),
            layoutCheckTool(),
            sceneRefitTool(),
            sceneDeleteTool(),
        ]
    }

    private func sceneCreateTool() -> Tool {
        Tool(
            name: "scene_create",
            description:
                "Create/overwrite a scene with all layers in one call. Returns outline and critic checks.",
            schema: schema(
                [
                    "id": prop("string"),
                    "duration": prop("number", "s (5)"),
                    "background": prop("string", "$token|color"),
                    "camera": prop("object", "{position,target,fov,dof}"),
                    "fog": prop("object", "{color,near,far}"),
                    "ambientSky": prop("string", "$token|color"),
                    "ambientGround": prop("string", "$token|color"),
                    "post": prop("object", "{exposure,contrast,saturation,vignette,grain,bloom}"),
                    "nodes": prop("array", nil, extra: ["items": ["type": "object"]]),
                    "copy_from": prop("string"),
                    "overwrite": prop("boolean"),
                    "draft": prop("boolean"),
                    "theme": prop("object"),
                ],
                required: ["id"])
        ) { [unowned self] a in
            let s = try requireStore()
            let id = try SafeName.id(try a.str("id"))
            if s.scenes[id] != nil && a["overwrite"]?.bool != true {
                throw ToolError("scene '\(id)' exists — use scene_apply, or overwrite:true")
            }
            var scene = Scene(id: id)
            if let from = a["copy_from"]?.string {
                scene = try s.scene(from); scene.id = id; scene.rev = s.scenes[id]?.rev ?? 0
                scene.draft = nil; scene.theme = nil
            }
            if a["draft"]?.bool == true { scene.draft = true }
            if let t = a["theme"] {
                guard let o = t.object else { throw ToolError("theme must be an object of tokens") }
                scene.theme = o.isEmpty ? nil : o
            }
            if let d = a["duration"]?.double { scene.duration = try SceneOps.duration(d) }
            if let bg = a["background"] { scene.background = try Prop(json: bg) }
            if let c = a["camera"] { scene.camera = try Prop(json: c) }
            if let f = a["fog"] { scene.fog = try Prop(json: f) }
            if let sky = a["ambientSky"] { scene.ambientSky = try Prop(json: sky) }
            if let ground = a["ambientGround"] { scene.ambientGround = try Prop(json: ground) }
            if let p = a["post"] { scene.post = try Prop(json: p) }
            if let nodes = a["nodes"]?.array {
                scene.nodes = try nodes.enumerated().map { i, n in
                    do { return try SceneOps.decodeNode(n) } catch { throw ToolError("node \(i): \(error)") }
                }
            }
            let saved = try saveValidated(scene, store: s, expectedRev: nil, summary: "create")
            return text(applyReport(saved, changed: saved.nodes.map(\.id), store: s))
        }
    }

    private func sceneGetTool() -> Tool {
        Tool(
            name: "scene_get",
            description:
                "Read a scene outline (~ for animated props), selected full node JSON (ids), or full:true. "
                + "Batch: scenes:[ids] or [\"*\"] with detail tree|outline|full and section nodes|sounds|meta "
                + "returns compact per-scene data (no cut hints). detail/section also work on a single scene.",
            schema: schema(
                [
                    "scene": prop("string"),
                    "scenes": prop(
                        "array", "Batch ids, or [\"*\"] for every scene", extra: ["items": ["type": "string"]]),
                    "ids": prop(
                        "array", "Full node JSON, or sound clip ids with section sounds. Single scene only.",
                        extra: ["items": ["type": "string"]]),
                    "full": prop("boolean"),
                    "detail": prop("string", nil, extra: ["enum": ["tree", "outline", "full"]]),
                    "section": prop("string", nil, extra: ["enum": ["nodes", "sounds", "meta"]]),
                ]), readOnly: true
        ) { [unowned self] a in
            let s = try requireStore()
            if a["scenes"] != nil {
                if a["scene"] != nil { throw ToolError("use 'scene' or 'scenes', not both") }
                if a["ids"] != nil { throw ToolError("'ids' needs a single 'scene'") }
                let detail = try SceneBatch.detail(a) ?? .outline
                let section = try SceneBatch.section(a)
                let ids = try SceneBatch.resolve(a, store: s)
                return text(SceneBatch.read(ids: ids, detail: detail, section: section, store: s))
            }
            let scene = try s.scene(try a.str("scene"))
            let detail = try SceneBatch.detail(a)
            let section = try SceneBatch.section(a)
            if let ids = a["ids"]?.array?.compactMap(\.string) {
                if let section {
                    var selected = scene
                    let missing: [String]
                    switch section {
                    case .sounds:
                        selected.audio = nil
                        selected.sounds = ids.compactMap { scene.sound($0) }
                        missing = ids.filter { scene.sound($0) == nil }
                    case .nodes:
                        selected.nodes = ids.compactMap { scene.node($0) }
                        missing = ids.filter { scene.node($0) == nil }
                    case .meta:
                        throw ToolError("ids selects nodes or sounds, not scene metadata.")
                    }
                    return text(
                        SceneBatch.text(selected, detail: detail ?? .full, section: section, project: s.project)
                            + (missing.isEmpty ? "" : "\nnot found: \(missing.joined(separator: ", "))"))
                }
                if detail != nil { throw ToolError("Specify section nodes or sounds to combine ids with detail.") }
                let nodes = ids.compactMap { scene.node($0) }
                let missing = ids.filter { scene.node($0) == nil }
                return text(
                    "rev \(scene.rev)\n" + nodes.map(compactJSON).joined(separator: "\n")
                        + (missing.isEmpty ? "" : "\nnot found: \(missing.joined(separator: ", "))"))
            }
            if a["full"]?.bool == true && section == nil { return text(compactJSON(scene)) }
            if detail != nil || section != nil {
                return text(SceneBatch.text(scene, detail: detail ?? .outline, section: section, project: s.project))
            }
            var out = Outline.scene(scene, project: s.project)
            for hint in SceneContinuity.hints(for: scene, in: s) { out += "\n" + hint }
            if !scene.isDraft {
                let imageSrcs = Array(
                    Set(scene.nodes.filter { $0.type == "image" }.compactMap { $0.props["src"]?.json.string })
                ).sorted()
                if !imageSrcs.isEmpty {
                    out +=
                        "\n(image assets in scene: \(imageSrcs.joined(separator: ", ")) — call render_frames to visually inspect the actual look before matching or extending this style)"
                }
            }
            return text(out)
        }
    }

    private func sceneApplyTool() -> Tool {
        Tool(
            name: "scene_apply",
            description:
                "Atomic batch ops on a scene (add, set, key, bars, remove, move, duplicate, shift, scene, sound). See guide('data') for bars. Returns rev, changed outlines, and critic checks. "
                + "Multi-scene: edits:[{scene,rev,ops}] prevalidates every edit, then saves the valid ones with per-scene results. "
                + "rev is required per edit (optimistic lock); stale or invalid edits are reported, not saved — re-read and retry just those. "
                + "strict:true saves nothing if any edit fails. Cancellation between scenes leaves saved scenes intact.",
            schema: schema(
                [
                    "scene": prop("string"),
                    "ops": prop("array", nil, extra: ["items": ["type": "object"]]),
                    "rev": prop("integer"),
                    "edits": prop(
                        "array", "Per-scene {scene,rev,ops}", extra: ["items": ["type": "object"]]),
                    "strict": prop("boolean", "Save nothing if any edit fails prevalidation"),
                ])
        ) { [unowned self] a in
            let s = try requireStore()
            if a["edits"] != nil {
                if a["scene"] != nil || a["ops"] != nil { throw ToolError("use 'edits' or 'scene'+'ops', not both") }
                return text(try applyBatch(a, store: s))
            }
            let scene = try s.scene(try a.str("scene"))
            guard let ops = a["ops"]?.array, !ops.isEmpty else { throw ToolError("ops must be a non-empty array") }
            let r = try SceneOps.apply(ops, to: scene)
            let saved = try saveValidated(
                r.scene, store: s,
                expectedRev: try a["rev"]?.double.map {
                    try SafeNumber.int($0, "rev", in: 0...SafeNumber.maxCount)
                },
                summary: r.summary)
            return text(applyReport(saved, changed: r.changed, store: s))
        }
    }

    private func applyBatch(_ a: [String: JSONValue], store s: ProjectStore) throws -> String {
        guard let edits = a["edits"]?.array, !edits.isEmpty else { throw ToolError("edits must be a non-empty array") }
        let strict = a["strict"]?.bool == true
        let expr = (try? renderer().evaluator.expr) ?? ExprEngine()
        let (prepared, failures) = SceneBatch.prevalidate(edits, store: s, expr: expr)
        if strict && !failures.isEmpty {
            return SceneBatch.report(
                saved: [], failures: failures, cancelled: [], total: edits.count, strict: true, store: s, expr: expr)
        }
        var saved: [(id: String, scene: Scene, changed: [String])] = []
        var cancelled: [SceneBatch.Failure] = []
        var saveFailures = failures
        for p in prepared {
            SceneBatchControl.beforeCommit?(p.id)
            if SceneBatchControl.isCancelled || Task.isCancelled {
                cancelled.append(.init(index: p.index, id: p.id, reason: "cancelled"))
                continue
            }
            do {
                let sc = try saveValidated(p.result.scene, store: s, expectedRev: p.rev, summary: p.result.summary)
                saved.append((p.id, sc, p.result.changed))
            } catch {
                saveFailures.append(.init(index: p.index, id: p.id, reason: "\(error)"))
            }
        }
        return SceneBatch.report(
            saved: saved, failures: saveFailures, cancelled: cancelled, total: edits.count, strict: false,
            store: s, expr: expr)
    }

    private func sceneDeleteTool() -> Tool {
        Tool(
            name: "scene_delete",
            description:
                "Only on explicit user request, never as routine cleanup. Delete one scene by ID (history kept). drafts:true deletes preview drafts and preserves recovery copies.",
            schema: schema([
                "scene": prop("string"),
                "drafts": prop("boolean"),
            ])
        ) { [unowned self] a in
            let s = try requireStore()
            if a["drafts"]?.bool == true {
                let ids = s.previewDrafts.map(\.id)
                if !ids.isEmpty {
                    try authorization.authorize(
                        .init(
                            capability: .delete, operation: "Delete preview drafts (\(ids.count))",
                            detail: ids.joined(separator: ", "), project: s.url.lastPathComponent))
                }
                for id in ids { try s.deleteScene(id) }
                return text(ids.isEmpty ? "no preview drafts" : "deleted drafts: \(ids.joined(separator: ", "))")
            }
            let id = try a.str("scene")
            _ = try s.scene(id)
            try authorization.authorize(
                .init(capability: .delete, operation: "Delete scene", detail: id, project: s.url.lastPathComponent))
            try s.deleteScene(id)
            return text("deleted \(id)")
        }
    }
}
