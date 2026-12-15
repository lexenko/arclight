import ArclightCore
import CoreGraphics
import Foundation

extension MCPServer {
    func saveValidated(_ p: Thumbnail, store s: ProjectStore, expectedRev: Int?, summary: String) throws -> Thumbnail {
        var problems: [String] = []
        let expr = try renderer().evaluator.expr
        for a in p.artboards {
            problems += Validator.validate(a.asScene(thumbnail: p.id), expr: expr).map { "\(a.id): \($0)" }
        }
        if !problems.isEmpty {
            throw ToolError("not saved — fix these:\n" + problems.map { "- \($0)" }.joined(separator: "\n"))
        }
        return try s.save(thumbnail: p, expectedRev: expectedRev, summary: summary, source: .ai)
    }

    func thumbnailOutline(_ p: Thumbnail, store s: ProjectStore, only: Set<String>? = nil) -> String {
        var out =
            "thumbnail \(p.id)\(p.name.map { " \"\($0)\"" } ?? "")  rev \(p.rev)  \(p.artboards.count) artboard(s)"
        switch p.theme {
        case .project: out += "  theme: project"
        case .detached(let t): out += "  theme: detached " + compactJSON(t)
        }
        out += "\n"
        let project = s.project.rendering(p)
        for a in p.artboards where only?.contains(a.id) ?? true {
            out +=
                "artboard \(a.id)\(a.name.map { " \"\($0)\"" } ?? "")  \(a.width)x\(a.height) at (\(Format.number(a.x)), \(Format.number(a.y)))\n"
            let body = Outline.scene(a.asScene(thumbnail: p.id), project: project).split(
                separator: "\n", omittingEmptySubsequences: false
            ).dropFirst()
            out += body.map { "  " + $0 }.joined(separator: "\n") + "\n"
        }
        return out
    }

    func thumbnailReport(_ p: Thumbnail, changed: [String], store s: ProjectStore) -> String {
        var lines = ["saved thumbnail \(p.id) rev \(p.rev) (\(p.artboards.map(\.id).joined(separator: ", ")))"]
        for c in changed.prefix(12) {
            let parts = c.split(separator: "/", maxSplits: 1).map(String.init)
            if parts.count == 2, let n = p.artboard(parts[0])?.nodes.first(where: { $0.id == parts[1] }) {
                lines.append("  \(parts[0])/" + Outline.node(n))
            } else if let a = p.artboard(c) {
                lines.append("  artboard \(a.id) \(a.width)x\(a.height) \(a.nodes.count) layers")
            } else {
                lines.append("  \(c) (removed)")
            }
        }
        if changed.count > 12 { lines.append("  … \(changed.count - 12) more") }
        return lines.joined(separator: "\n")
    }

    static func artboardSize(_ v: JSONValue?) throws -> [Int]? {
        guard let v else { return nil }
        if case .string(let preset) = v {
            guard let z = ArtboardPresets.size(preset) else {
                throw ToolError("unknown size preset '\(preset)' — \(ArtboardPresets.names.joined(separator: ", "))")
            }
            return z
        }
        return try canvasSize(v)
    }

    func thumbnailTools() -> [Tool] {
        [
            thumbnailListTool(),
            thumbnailCreateTool(),
            thumbnailGetTool(),
            thumbnailApplyTool(),
            thumbnailDeleteTool(),
            thumbnailRenderTool(),
        ]
    }

    private func thumbnailListTool() -> Tool {
        Tool(
            name: "thumbnail_list",
            description: "List project thumbnail pages and artboards.",
            schema: schema([:]), readOnly: true
        ) { [unowned self] _ in
            let s = try requireStore()
            if s.orderedThumbnails.isEmpty { return text("no thumbnails yet — thumbnail_create") }
            return text(
                s.orderedThumbnails.map { p in
                    "thumbnail \(p.id)\(p.name.map { " \"\($0)\"" } ?? "")  rev \(p.rev)  "
                        + p.artboards.map { "\($0.id) \($0.width)x\($0.height) (\($0.nodes.count) layers)" }
                        .joined(separator: " · ")
                }.joined(separator: "\n"))
        }
    }

    private func thumbnailCreateTool() -> Tool {
        Tool(
            name: "thumbnail_create",
            description: "Create/overwrite a thumbnail page (1280x720 default) with artboards & layers in one call.",
            schema: schema(
                [
                    "id": prop("string"),
                    "name": prop("string"),
                    "artboards": prop(
                        "array",
                        "{id,name,size,x,y,background,post,nodes}",
                        extra: ["items": ["type": "object"]]),
                    "theme": prop("object"),
                    "copy_from": prop("string"),
                    "overwrite": prop("boolean"),
                ], required: ["id"])
        ) { [unowned self] a in
            let s = try requireStore()
            let id = try SafeName.id(try a.str("id"))
            if s.thumbnails[id] != nil && a["overwrite"]?.bool != true {
                throw ToolError("thumbnail '\(id)' exists — use thumbnail_apply, or overwrite:true")
            }
            var p = Thumbnail(id: id)
            if let from = a["copy_from"]?.string { p = try s.thumbnail(from); p.id = id }
            p.rev = s.thumbnails[id]?.rev ?? 0
            if let n = a["name"]?.string { p.name = n }
            if let t = a["theme"] { p.theme = try t.decoded(as: ThemeLink.self) }
            if let list = a["artboards"]?.array {
                p.artboards = []
                for (i, v) in list.enumerated() {
                    guard var o = v.object else { throw ToolError("artboard \(i) must be an object") }
                    let aid = try SafeName.id(o["id"]?.string ?? p.uniqueArtboardId("a"), what: "artboard id")
                    guard p.artboard(aid) == nil else { throw ToolError("duplicate artboard id '\(aid)'") }
                    var ab = Artboard(id: aid)
                    ab.background = .value("$bg")
                    (ab.x, ab.y) = p.nextArtboardOrigin()
                    if let z = try MCPServer.artboardSize(o["size"]) { ab.size = z }
                    o["size"] = nil
                    do {
                        try ThumbnailOps.setFields(o, on: &ab)
                        ab.nodes = try (o["nodes"]?.array ?? []).enumerated().map { k, n in
                            do { return try SceneOps.decodeNode(n) } catch {
                                throw ToolError("node \(k): \(error)")
                            }
                        }
                    } catch let e as ToolError { throw ToolError("artboard \(aid): \(e)") } catch {
                        throw ToolError("artboard \(aid): \(error)")
                    }
                    p.artboards.append(ab)
                }
            }
            if p.artboards.isEmpty {
                var ab = Artboard(id: "a", name: "A"); ab.background = .value("$bg"); p.artboards = [ab]
            }
            let saved = try saveValidated(p, store: s, expectedRev: nil, summary: "create")
            return text(
                thumbnailReport(saved, changed: saved.artboards.map(\.id), store: s) + "\n"
                    + thumbnailOutline(saved, store: s))
        }
    }

    private func thumbnailGetTool() -> Tool {
        Tool(
            name: "thumbnail_get",
            description: "Read thumbnail outline, full layer JSON by ids, or full:true.",
            schema: schema(
                [
                    "thumbnail": prop("string"),
                    "artboard": prop("string"),
                    "ids": prop("array", nil, extra: ["items": ["type": "string"]]),
                    "full": prop("boolean"),
                ], required: ["thumbnail"]), readOnly: true
        ) { [unowned self] a in
            let s = try requireStore()
            let p = try s.thumbnail(try a.str("thumbnail"))
            if a["full"]?.bool == true { return text(compactJSON(p)) }
            if let ids = a["ids"]?.array?.compactMap(\.string) {
                let ab = try p.artboards[p.index(of: a["artboard"]?.string ?? p.artboards.first?.id ?? "")]
                let nodes = ids.compactMap { id in ab.nodes.first { $0.id == id } }
                let missing = ids.filter { id in !ab.nodes.contains { $0.id == id } }
                return text(
                    "rev \(p.rev) artboard \(ab.id)\n" + nodes.map(compactJSON).joined(separator: "\n")
                        + (missing.isEmpty ? "" : "\nnot found: \(missing.joined(separator: ", "))"))
            }
            if let only = a["artboard"]?.string {
                _ = try p.index(of: only)
                return text(thumbnailOutline(p, store: s, only: [only]))
            }
            return text(thumbnailOutline(p, store: s))
        }
    }

    private func thumbnailApplyTool() -> Tool {
        Tool(
            name: "thumbnail_apply",
            description:
                "Atomic batch ops on a thumbnail page: layer ops (add/set/key/remove/move/duplicate/scene) + artboard_add/set/duplicate/remove/move & thumbnail.",
            schema: schema(
                [
                    "thumbnail": prop("string"),
                    "artboard": prop("string"),
                    "ops": prop("array", nil, extra: ["items": ["type": "object"]]),
                    "rev": prop("integer"),
                ], required: ["thumbnail", "ops"])
        ) { [unowned self] a in
            let s = try requireStore()
            let p = try s.thumbnail(try a.str("thumbnail"))
            guard var ops = a["ops"]?.array, !ops.isEmpty else { throw ToolError("ops must be a non-empty array") }
            ops = try ops.map { op in
                guard var o = op.object, o["op"]?.string?.hasPrefix("artboard_") == true,
                    let z = o["size"], case .string = z
                else { return op }
                o["size"] = .array((try MCPServer.artboardSize(z) ?? []).map { .number(Double($0)) })
                return .object(o)
            }
            let r = try ThumbnailOps.apply(ops, to: p, artboard: a["artboard"]?.string)
            let saved = try saveValidated(
                r.thumbnail, store: s,
                expectedRev: try a["rev"]?.double.map {
                    try SafeNumber.int($0, "rev", in: 0...SafeNumber.maxCount)
                },
                summary: r.summary)
            return text(thumbnailReport(saved, changed: r.changed, store: s))
        }
    }

    private func thumbnailDeleteTool() -> Tool {
        Tool(
            name: "thumbnail_delete",
            description: "Delete a thumbnail page (history kept).",
            schema: schema(["thumbnail": prop("string")], required: ["thumbnail"])
        ) { [unowned self] a in
            let s = try requireStore()
            let id = try a.str("thumbnail")
            _ = try s.thumbnail(id)
            try authorization.authorize(
                .init(capability: .delete, operation: "Delete thumbnail", detail: id, project: s.url.lastPathComponent))
            try s.deleteThumbnail(id)
            return text("deleted thumbnail \(id)")
        }
    }

    private func thumbnailRenderTool() -> Tool {
        Tool(
            name: "thumbnail_render",
            description: "Render thumbnail artboards as a contact sheet; feed:true adds 360x202 YouTube feed previews.",
            schema: schema(
                [
                    "thumbnail": prop("string"),
                    "artboards": prop("array", nil, extra: ["items": ["type": "string"]]),
                    "scale": prop("number", "0.4"),
                    "feed": prop("boolean", "360x202 mock"),
                    "save": prop("string"),
                ], required: ["thumbnail"]), readOnly: true
        ) { [unowned self] a in
            let s = try requireStore()
            let p = try s.thumbnail(try a.str("thumbnail"))
            let ids = a["artboards"]?.array?.compactMap(\.string) ?? p.artboards.map(\.id)
            let boards = try ids.prefix(9).map { p.artboards[try p.index(of: $0)] }
            guard !boards.isEmpty else { throw ToolError("the thumbnail has no artboards") }
            let scale = min(max(a["scale"]?.double ?? 0.4, 0.05), 1)
            let r = try renderer()
            let project = s.project.rendering(p)
            var imgs: [CGImage] = [], labels: [String] = []
            for b in boards {
                let img = try r.image(
                    scene: b.asScene(thumbnail: p.id), project: project, assets: s.assetsURL, time: 0, scale: scale)
                imgs.append(img); labels.append("\(b.id) \(b.width)x\(b.height)")
                if a["feed"]?.bool == true {
                    let feed = try r.image(
                        scene: b.asScene(thumbnail: p.id), project: project, assets: s.assetsURL, time: 0,
                        scale: 360 / Double(max(b.width, 1)))
                    imgs.append(FeedMock.badge(feed)); labels.append("\(b.id) feed")
                }
            }
            let sheet = try ContactSheet.tile(imgs, labels: labels)
            if let path = a["save"]?.string { try ImageFile.writePNG(sheet, to: outputURL(path, in: s)) }
            guard let jpg = ContactSheet.jpeg(sheet) else { throw ToolError("encode failed") }
            return [
                ["type": "image", "data": .string(jpg.base64EncodedString()), "mimeType": "image/jpeg"],
                ["type": "text", "text": .string("\(p.id) rev \(p.rev): \(labels.joined(separator: ", "))")],
            ]
        }
    }
}
