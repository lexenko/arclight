import ArclightCore
import Foundation

extension MCPServer {
    var assetLibrary: AssetLibrary { assetLibraryOverride ?? AssetLibrary() }

    func assetLibraryTools() -> [Tool] {
        [
            librarySearchTool(),
            libraryImportTool(),
        ]
    }

    private func librarySearchTool() -> Tool {
        Tool(
            name: "library_search",
            description:
                "Search free CC0 Poly Haven 3D models (furniture, props, plants, lamps) and tiling textures (wood, stone, fabric, metal). Pass matching kind in library_import.",
            schema: schema(
                [
                    "query": prop("string", "English nouns"),
                    "kind": prop("string", nil, extra: ["enum": ["model", "texture"]]),
                    "limit": prop("integer", "1–20"),
                ], required: ["query"]),
            readOnly: true
        ) { [unowned self] a in
            let kind = AssetLibrary.Kind(rawValue: a["kind"]?.string ?? "model") ?? .model
            let q = try a.str("query")
            let limit = try SafeNumber.int(a["limit"]?.double ?? 8, "limit", in: 1...20)
            let lib = assetLibrary
            let items = try blocking { try await lib.search(q, kind: kind, limit: limit) }
            guard !items.isEmpty else {
                return text(
                    "nothing in the library for “\(q)” (\(kind.rawValue)s). Try another plain noun, or generate it (\(kind == .model ? "model_generate" : "image_generate with a seamless texture prompt"))."
                )
            }
            return text(
                items.map(\.line).joined(separator: "\n")
                    + "\nlibrary_import {id\(kind == .model ? ", scene to place it" : "")} to use one (free).")
        }
    }

    private func libraryImportTool() -> Tool {
        Tool(
            name: "library_import",
            description:
                "Import a free Poly Haven asset into assets/. kind MUST match library_search (model → .glb + optional placement & turntable; texture → .jpg for {\"src\", \"tile\":[u,v]}).",
            schema: schema(
                [
                    "id": prop("string", "Id from library_search"),
                    "kind": prop("string", "MUST match search", extra: ["enum": ["model", "texture"]]),
                    "resolution": prop("string", nil, extra: ["enum": ["1k", "2k"]]),
                    "scene": prop("string", "Place model in scene"),
                    "x": prop("number"),
                    "y": prop("number"),
                    "z": prop("number"),
                    "size": prop("number", "Max px (400)"),
                    "layer": prop("string"),
                ], required: ["id"])
        ) { [unowned self] a in
            let s = try requireStore()
            let id = try a.str("id")
            guard !id.isEmpty, id.allSatisfy({ $0.isLetter || $0.isNumber || $0 == "_" || $0 == "-" }) else {
                throw ToolError("id '\(id)' isn't a library id")
            }
            let kind = AssetLibrary.Kind(rawValue: a["kind"]?.string ?? "model") ?? .model
            let res = a["resolution"]?.string == "2k" ? "2k" : "1k"
            if let sid = a["scene"]?.string { _ = try s.scene(sid) }
            let lib = assetLibrary
            if kind == .texture {
                let name = try blocking { try await lib.importTexture(id, resolution: res, store: s) }
                return text(
                    "asset \(name) (free, CC0) — use as {\"src\": \"\(name)\", \"tile\": [2, 2]} on a box face or as an image"
                )
            }
            let name = try blocking { try await lib.importModel(id, resolution: res, store: s) }
            var lines = ["asset \(name) (free, CC0 from Poly Haven)"]
            if let sid = a["scene"]?.string {
                let scene = try s.scene(sid)
                let (w, h) = s.project.size(for: scene)
                let base = a["layer"]?.string ?? ((name as NSString).deletingPathExtension)
                let node: [String: JSONValue] = [
                    "id": .string(SceneOps.uniqueId(base, in: scene)), "type": "model", "src": .string(name),
                    "x": .number(a["x"]?.double ?? Double(w) / 2), "y": .number(a["y"]?.double ?? Double(h) / 2),
                    "z": .number(a["z"]?.double ?? 0), "size": .number(a["size"]?.double ?? 400),
                ]
                let applied = try SceneOps.apply([["op": "add", "node": .object(node)]], to: scene)
                let saved = try saveValidated(applied.scene, store: s, expectedRev: scene.rev, summary: "add \(id)")
                lines.append(applyReport(saved, changed: applied.changed, store: s))
            }
            var out: [JSONValue] = []
            if let r3 = try? renderer(),
                let img = try? ContactSheet.render(
                    renderer: r3, scene: ModelAI.turntable(name, project: s.project), project: s.project,
                    assets: s.assetsURL, times: [0, 1, 2, 3], scale: 0.2),
                let jpg = ContactSheet.jpeg(img)
            {
                out.append(["type": "image", "data": .string(jpg.base64EncodedString()), "mimeType": "image/jpeg"])
            }
            return out + text(lines.joined(separator: "\n"))
        }
    }
}
