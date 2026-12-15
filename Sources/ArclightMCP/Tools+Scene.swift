import ArclightCore
import Foundation

extension MCPServer {
    func sceneTools() -> [Tool] {
        [
            sceneCreateTool(),
            sceneGetTool(),
            sceneApplyTool(),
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
            description: "Read a scene outline (~ for animated props), selected full node JSON (ids), or full:true.",
            schema: schema(
                [
                    "scene": prop("string"),
                    "ids": prop("array", "Full node JSON", extra: ["items": ["type": "string"]]),
                    "full": prop("boolean"),
                ], required: ["scene"]), readOnly: true
        ) { [unowned self] a in
            let s = try requireStore()
            let scene = try s.scene(try a.str("scene"))
            if a["full"]?.bool == true { return text(compactJSON(scene)) }
            if let ids = a["ids"]?.array?.compactMap(\.string) {
                let nodes = ids.compactMap { scene.node($0) }
                let missing = ids.filter { scene.node($0) == nil }
                return text(
                    "rev \(scene.rev)\n" + nodes.map(compactJSON).joined(separator: "\n")
                        + (missing.isEmpty ? "" : "\nnot found: \(missing.joined(separator: ", "))"))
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
                "Atomic batch ops on a scene (add, set, key, remove, move, duplicate, shift, scene, sound). Returns rev, changed outlines, and critic checks.",
            schema: schema(
                [
                    "scene": prop("string"),
                    "ops": prop("array", nil, extra: ["items": ["type": "object"]]),
                    "rev": prop("integer"),
                ],
                required: ["scene", "ops"])
        ) { [unowned self] a in
            let s = try requireStore()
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

    private func sceneDeleteTool() -> Tool {
        Tool(
            name: "scene_delete",
            description: "Delete a scene (history kept) or all drafts (drafts:true).",
            schema: schema([
                "scene": prop("string"),
                "drafts": prop("boolean"),
            ])
        ) { [unowned self] a in
            let s = try requireStore()
            if a["drafts"]?.bool == true {
                let ids = s.draftScenes.map(\.id)
                if !ids.isEmpty {
                    try authorization.authorize(
                        .init(
                            capability: .delete, operation: "Delete all draft scenes (\(ids.count))",
                            detail: ids.joined(separator: ", "), project: s.url.lastPathComponent))
                }
                for id in ids { try s.deleteScene(id) }
                return text(ids.isEmpty ? "no drafts" : "deleted drafts: \(ids.joined(separator: ", "))")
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
