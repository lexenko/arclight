import ArclightCore
import Foundation

extension MCPServer {
    func libraryTools() -> [Tool] {
        [
            templateListTool(),
            templateInstantiateTool(),
            templateSaveTool(),
            projectCheckTool(),
            assetWriteTool(),
            symbolSaveTool(),
            symbolListTool(),
        ]
    }

    private func templateListTool() -> Tool {
        Tool(
            name: "template_list",
            description: "List built-in/user/project motion and thumbnail templates with parameter defaults.",
            schema: schema([
                "category": prop("string"),
                "kind": prop("string", nil, extra: ["enum": ["scene", "thumbnail"]]),
            ]), readOnly: true
        ) { [unowned self] a in
            let all = Templates.all(project: store?.url).filter { t in
                (a["category"]?.string.map { t.category == $0 } ?? true)
                    && (a["kind"]?.string.map { $0 == "thumbnail" ? t.isThumbnail : !t.isThumbnail } ?? true)
            }
            let lines = all.map { t -> String in
                let ps = t.params.map { "\($0.name)=\($0.default.map { compactJSON($0) } ?? "?")" }.joined(
                    separator: ", ")
                return
                    "\(t.id)\(t.isThumbnail ? " (thumbnail)" : "") — \(t.name)\(t.category.map { " [\($0)]" } ?? ""): \(t.description ?? "")\n  params: \(ps)"
            }
            return text(lines.isEmpty ? "no templates" : lines.joined(separator: "\n"))
        }
    }

    private func templateInstantiateTool() -> Tool {
        Tool(
            name: "template_instantiate",
            description: "Instantiate a scene or thumbnail artboard from a template with params.",
            schema: schema(
                [
                    "template": prop("string"),
                    "scene": prop("string"),
                    "thumbnail": prop("string"),
                    "artboard": prop("string"),
                    "params": prop("object"),
                    "overwrite": prop("boolean"),
                ],
                required: ["template"])
        ) { [unowned self] a in
            let s = try requireStore()
            if let pid = a["thumbnail"]?.string {
                return try instantiateThumbnailTemplate(a, thumbnail: pid, store: s)
            }
            guard a["scene"]?.string != nil else { throw ToolError("give scene (a new scene id) or thumbnail") }
            let id = try SafeName.id(try a.str("scene"), what: "scene")
            guard let t = Templates.get(try a.str("template"), project: s.url) else {
                throw ToolError(
                    "unknown template — available: \(Templates.all(project: s.url).map(\.id).joined(separator: ", "))"
                )
            }
            if s.scenes[id] != nil && a["overwrite"]?.bool != true {
                throw ToolError("scene '\(id)' exists — pick another id or overwrite:true")
            }
            var scene = try Templates.instantiate(
                t, params: a["params"]?.object ?? [:], sceneId: id, canvas: s.project.size(for: Scene(id: id)))
            scene.rev = s.scenes[id]?.rev ?? 0
            try validate(scene)
            if let tokens = t.theme {
                var p = s.project
                var changed = false
                for (k, v) in tokens where p.theme[k] == nil { p.theme[k] = v; changed = true }
                if changed { try s.update(project: p) }
            }
            let saved = try s.save(scene: scene, summary: "template \(t.id)", source: .ai)
            return text(applyReport(saved, changed: saved.nodes.map(\.id), store: s))
        }
    }

    private func templateSaveTool() -> Tool {
        Tool(
            name: "template_save",
            description: "Save a scene as a parameterized reusable template.",
            schema: schema(
                [
                    "scene": prop("string"),
                    "id": prop("string"),
                    "name": prop("string"),
                    "description": prop("string"),
                    "category": prop("string"),
                    "params": prop("array", "[{name,target,label?,kind?}]", extra: ["items": ["type": "object"]]),
                    "scope": prop("string", nil, extra: ["enum": ["project", "user"]]),
                ],
                required: ["scene", "id", "name"])
        ) { [unowned self] a in
            let s = try requireStore()
            let scene = try s.scene(try a.str("scene"))
            var params: [(Template.Param, String)] = []
            for p in a["params"]?.array?.compactMap(\.object) ?? [] {
                guard let n = p["name"]?.string, let target = p["target"]?.string else {
                    throw ToolError("each param needs name and target")
                }
                params.append(
                    (
                        Template.Param(
                            name: n, label: p["label"]?.string, kind: p["kind"]?.string, doc: p["doc"]?.string),
                        target
                    ))
            }
            var t = try Templates.make(
                from: scene, id: try SafeName.id(try a.str("id")), name: try a.str("name"),
                description: a["description"]?.string,
                params: params)
            t.category = a["category"]?.string
            let url = try Templates.save(
                t, scope: Templates.Scope(rawValue: a["scope"]?.string ?? "project") ?? .project, project: s.url)
            return text("saved template \(t.id) (\(t.params.count) params) → \(url.path)")
        }
    }

    private func projectCheckTool() -> Tool {
        Tool(
            name: "project_check",
            description: "Validate the whole project (props, expressions, fonts, assets, symbols, tokens).",
            schema: schema([:]), readOnly: true
        ) { [unowned self] _ in
            let s = try requireStore()
            let probs = Doctor.check(s, expr: try renderer().evaluator.expr)
            return text(Doctor.report(probs))
        }
    }

    private func assetWriteTool() -> Tool {
        Tool(
            name: "asset_write",
            description: "Create an image asset in assets/ from svg (rasterized to PNG) or base64 image data.",
            schema: schema(
                [
                    "name": prop("string"),
                    "svg": prop("string"),
                    "base64": prop("string"),
                    "width": prop("number", "SVG px (1024)"),
                ],
                required: ["name"])
        ) { [unowned self] a in
            let s = try requireStore()
            let name = try SafeName.fileName(try a.str("name"))
            let w: AssetWriter.Written
            if let svg = a["svg"]?.string {
                w = try AssetWriter.writeSVG(
                    svg, name: name, width: try SafeNumber.int(a["width"]?.double ?? 1024, "width", in: 1...8192),
                    to: s)
            } else if let b64 = a["base64"]?.string {
                let clean = b64.replacingOccurrences(of: "^data:[^,]*,", with: "", options: .regularExpression)
                guard let data = Data(base64Encoded: clean, options: .ignoreUnknownCharacters) else {
                    throw ToolError("base64 is not valid")
                }
                w = try AssetWriter.writeImage(data, name: name, to: s)
            } else {
                throw ToolError("send either svg or base64")
            }
            return text(
                "src: \(w.src)  (\(w.width)×\(w.height) px) — use {\"type\":\"image\",\"src\":\"\(w.src)\"}")
        }
    }

    private func symbolSaveTool() -> Tool {
        Tool(
            name: "symbol_save",
            description: "Save a vector SVG path symbol (pack/id) for symbol layers or repeaters.",
            schema: schema(
                [
                    "pack": prop("string"), "id": prop("string"),
                    "path": prop("string", "SVG d"),
                    "name": prop("string"),
                    "rim": prop("string"),
                    "evenodd": prop("boolean"),
                    "scope": prop("string", "project|library"),
                ],
                required: ["pack", "id", "path"])
        ) { [unowned self] a in
            let scope = AssetWriter.SymbolScope(rawValue: a["scope"]?.string ?? "project") ?? .project
            if scope == .project { _ = try requireStore() }
            let id = try AssetWriter.saveSymbol(
                pack: try SafeName.id(try a.str("pack"), what: "pack"), id: try SafeName.id(try a.str("id")),
                name: a["name"]?.string, path: try a.str("path"),
                rim: a["rim"]?.string, evenOdd: a["evenodd"]?.bool ?? false, scope: scope, project: store?.url)
            return text("symbol: \(id) (\(scope.rawValue)) — use {\"type\":\"symbol\",\"symbol\":\"\(id)\"}")
        }
    }

    private func symbolListTool() -> Tool {
        Tool(
            name: "symbol_list",
            description: "List available vector symbol packs and ids.",
            schema: schema(["pack": prop("string")]), readOnly: true
        ) { [unowned self] a in
            let all = Symbols.all(project: store?.url).filter { s in a["pack"]?.string.map { s.pack == $0 } ?? true
            }
            let packs = Dictionary(grouping: all, by: \.pack).sorted { $0.key < $1.key }
            return text(
                packs.map { "\($0.key): " + $0.value.map { $0.id }.joined(separator: ", ") }.joined(separator: "\n")
            )
        }
    }

    func instantiateThumbnailTemplate(
        _ a: [String: JSONValue], thumbnail pid: String, store s: ProjectStore
    ) throws
        -> [JSONValue]
    {
        let tid = try a.str("template")
        guard let t = Templates.get(tid, project: s.url) else {
            throw ToolError(
                "unknown template — thumbnail templates: \(Templates.all(project: s.url).filter(\.isThumbnail).map(\.id).joined(separator: ", "))"
            )
        }
        try SafeName.id(pid, what: "thumbnail")
        var p = s.thumbnails[pid] ?? Thumbnail(id: pid, name: t.name)
        let aid = try SafeName.id(
            a["artboard"]?.string
                ?? p.uniqueArtboardId(String(tid.replacingOccurrences(of: "thumb-", with: "").prefix(24))),
            what: "artboard")
        guard p.artboard(aid) == nil else { throw ToolError("artboard '\(aid)' exists in \(pid)") }
        var ab = try Templates.instantiateArtboard(t, params: a["params"]?.object ?? [:], artboardId: aid, store: s)
        (ab.x, ab.y) = p.nextArtboardOrigin()
        p.artboards.append(ab)
        if let tokens = t.theme {
            var pr = s.project
            var changed = false
            for (k, v) in tokens where pr.theme[k] == nil { pr.theme[k] = v; changed = true }
            if changed { try s.update(project: pr) }
        }
        let saved = try saveValidated(p, store: s, expectedRev: s.thumbnails[pid]?.rev, summary: "template \(t.id)")
        return text(thumbnailReport(saved, changed: [aid], store: s))
    }
}
