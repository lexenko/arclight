import ArclightCore
import Foundation

extension MCPServer {
    func libraryTools() -> [Tool] {
        [
            templateListTool(),
            templateInstantiateTool(),
            templateSaveTool(),
            projectCheckTool(),
            assetListTool(),
            assetWriteTool(),
            symbolSaveTool(),
            symbolListTool(),
            audioJobsTool(),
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
            description:
                "Validate project scenes, fonts, assets, symbols and tokens. Use drafts:true to include previews.",
            schema: schema(["drafts": prop("boolean")]), readOnly: true
        ) { [unowned self] args in
            let s = try requireStore()
            let expr = try renderer().evaluator.expr
            var probs = Doctor.check(s, expr: expr)
            if args["drafts"]?.bool == true {
                probs += Doctor.checkScenes(s.draftScenes, in: s, expr: expr)
            }
            let report = Doctor.report(probs)
            guard chat, probs.isEmpty, !pendingCutReviews.isEmpty else { return text(report) }
            let pending = s.orderedScenes.filter {
                pendingCutReviews[$0.id] == $0.rev && !$0.isDraft && $0.duration >= 3 && !$0.nodes.isEmpty
            }
            guard let first = pending.first else { return text(report) }
            let args = compactJSON(["scene": first.id])
            let count = pending.count == 1 ? "one changed cut" : "\(pending.count) changed cuts"
            return text(
                report
                    + "\nStructure checked. This session still has \(count) without review_cut at the current revision. Start with review_cut \(args). Check what changes between the opening and ending, and how the sound carries it."
            )

        }
    }

    private func assetWriteTool() -> Tool {
        Tool(
            name: "asset_write",
            description:
                "Create a local 3D solid, image or precise SVG graphic. Supply one of solid, path (image or SVG), svg or base64. Use the returned src, which may have a numeric suffix. External reads need approval. For existing 3D files use asset_import. For original figurative art check image_status.",
            schema: schema(
                [
                    "name": prop("string"),
                    "path": prop("string", "Image or .svg file: an assets/ name or a full path"),
                    "svg": prop(
                        "string",
                        "Inline SVG. For procedural drawing use <repeat count=\"50\"> with {numeric formulas} inside the SVG. See guide(\"marks\")."
                    ),
                    "base64": prop(
                        "string", "Image bytes, or a .obj sketch with numeric vertices and triangular faces only."),
                    "solid": prop(
                        "string", "Generate an offline model with centered pivot. Cylinder axis is Y.",
                        extra: ["enum": ["sphere", "cylinder", "roundedBox"]]),
                    "dimensions": prop(
                        "array",
                        "Solid proportions [width,height,depth]. Set model size to the largest for these exact dimensions.",
                        extra: ["items": prop("number"), "minItems": 3, "maxItems": 3]),
                    "bevel": prop("number", "Rounded box edge radius in the same units as dimensions."),
                    "width": prop("number", "SVG px (1024)"),
                ],
                required: ["name"])
        ) { [unowned self] a in
            let s = try requireStore()
            let name = try SafeName.fileName(try a.str("name"))
            func model(_ src: String) -> [JSONValue] {
                ImageAI.recordAsset(src, in: s, imported: false)
                return text(
                    "src: \(src)\nUse a model layer with this src, color and size (longest dimension). Reuse the asset for instances."
                )
            }
            if let solid = a["solid"] {
                guard let kind = solid.string, a["path"] == nil, a["svg"] == nil, a["base64"] == nil, a["width"] == nil,
                    a["dimensions"] == nil || a["dimensions"]?.array?.count == 3,
                    a["bevel"] == nil || a["bevel"]?.double != nil
                else { throw ToolError("Use solid alone with optional dimensions [width,height,depth] and bevel.") }
                let dimensions = a["dimensions"]?.doubles ?? [1, 1, 1]
                return model(
                    try AssetWriter.writeSolid(
                        kind, dimensions: dimensions, bevel: a["bevel"]?.double, name: name, to: s))
            }
            guard a["bevel"] == nil, a["dimensions"] == nil else {
                throw ToolError("Set solid to use dimensions or bevel.")
            }
            let w: AssetWriter.Written
            if let path = a["path"]?.string {
                guard a["svg"]?.string == nil, a["base64"]?.string == nil else {
                    throw ToolError("send only one of path, svg or base64")
                }
                let url = try authorization.externalFile(
                    path.contains("/") ? URL(expandingPath: path) : s.assetsURL.appendingPathComponent(path), in: s)
                let data = try AssetSource.read(url)
                if url.pathExtension.lowercased() == "svg" || AssetSource.isSVG(data) {
                    w = try AssetWriter.writeSVG(
                        try AssetSource.svgText(data), name: name,
                        width: try SafeNumber.int(a["width"]?.double ?? 1024, "width", in: 1...8192), to: s)
                } else {
                    w = try AssetWriter.writeImage(data, name: name, to: s)
                }
            } else if let svg = a["svg"]?.string {
                guard a["base64"]?.string == nil else { throw ToolError("send only one of path, svg or base64") }
                try AssetSource.checkInline(
                    svg, what: "svg", recovery: "save it to a .svg file and pass path: asset_write {name, path}")
                w = try AssetWriter.writeSVG(
                    SVGMarks.expand(svg), name: name,
                    width: try SafeNumber.int(a["width"]?.double ?? 1024, "width", in: 1...8192),
                    to: s)
            } else if let b64 = a["base64"]?.string {
                try AssetSource.checkInline(
                    b64, what: "base64",
                    recovery: "save the image to a file and pass path: asset_write {name, path}")
                let clean = b64.replacingOccurrences(of: "^data:[^,]*,", with: "", options: .regularExpression)
                guard let data = Data(base64Encoded: clean, options: .ignoreUnknownCharacters) else {
                    throw ToolError("base64 is not valid")
                }
                if (name as NSString).pathExtension.lowercased() == "obj" {
                    return model(try AssetWriter.writeTriangles(data, name: name, to: s))
                }
                w = try AssetWriter.writeImage(data, name: name, to: s)
            } else {
                throw ToolError("send solid, path, svg or base64")
            }
            ImageAI.recordAsset(w.src, in: s, imported: false)
            return text(
                "src: \(w.src)\(rasterSummary(s.assetsURL.appendingPathComponent(w.src))) — use {\"type\":\"image\",\"src\":\"\(w.src)\"}"
            )
        }
    }

    private func symbolSaveTool() -> Tool {
        Tool(
            name: "symbol_save",
            description:
                "Save a vector SVG path symbol (pack/id) for symbol layers or repeaters. Give path (SVG d data) or svg_path (an SVG file to take the <path d> data from); external reads need user approval.",
            schema: schema(
                [
                    "pack": prop("string"), "id": prop("string"),
                    "path": prop("string", "SVG d"),
                    "svg_path": prop("string", "SVG file (or a file of raw d data): an assets/ name or a full path"),
                    "name": prop("string"),
                    "rim": prop("string"),
                    "evenodd": prop("boolean"),
                    "scope": prop("string", "project|library"),
                ],
                required: ["pack", "id"])
        ) { [unowned self] a in
            let scope = AssetWriter.SymbolScope(rawValue: a["scope"]?.string ?? "project") ?? .project
            if scope == .project { _ = try requireStore() }
            let inline = a["path"]?.string, file = a["svg_path"]?.string
            guard (inline == nil) != (file == nil) else {
                throw ToolError(
                    inline != nil
                        ? "send only one of path (SVG d data) or svg_path (an SVG file)"
                        : "send path (SVG d data) or svg_path (an SVG file)")
            }
            let d: String
            if let file {
                let s = try requireStore()
                let url = try authorization.externalFile(
                    file.contains("/") ? URL(expandingPath: file) : s.assetsURL.appendingPathComponent(file), in: s)
                let data = try AssetSource.read(url)
                guard data.count <= AssetSource.maxInlineBytes else {
                    throw ToolError(
                        "SVG file is larger than \(AssetSource.maxInlineBytes / 1024 / 1024) MB — simplify it or pass path (the d data) directly"
                    )
                }
                d = try AssetSource.symbolPath(fromFile: data)
            } else {
                d = try a.str("path")
            }
            let id = try AssetWriter.saveSymbol(
                pack: try SafeName.id(try a.str("pack"), what: "pack"), id: try SafeName.id(try a.str("id")),
                name: a["name"]?.string, path: d,
                rim: a["rim"]?.string, evenOdd: a["evenodd"]?.bool ?? false, scope: scope, project: store?.url)
            return text("symbol: \(id) (\(scope.rawValue)) — use {\"type\":\"symbol\",\"symbol\":\"\(id)\"}")
        }
    }

    private func audioJobsTool() -> Tool {
        Tool(
            name: "audio_jobs",
            description:
                "Read-only summary of recorded audio generations: ok/rejected counts, requested seconds, models, durations and known list prices. Metadata only — no prompts are stored.",
            schema: schema([:]), readOnly: true
        ) { [unowned self] _ in
            let s = try requireStore()
            return text(AudioJobLedger.summary(s))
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
