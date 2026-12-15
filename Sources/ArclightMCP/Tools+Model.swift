import ArclightCore
import CoreGraphics
import Foundation

extension MCPServer {
    func modelTools() -> [Tool] {
        [
            Tool(
                name: "model_generate",
                description:
                    "Generate a single-object .glb 3D model via fal.ai (paid; check free library_search first) and optionally place it in scene.",
                schema: schema(
                    [
                        "prompt": prop("string"),
                        "source": prop("string", "Image asset"),
                        "quality": prop(
                            "string", "draft ($0.02)|standard ($0.30)",
                            extra: ["enum": ["draft", "standard"]]),
                        "model": prop("string"),
                        "name": prop("string"),
                        "scene": prop("string"),
                        "id": prop("string"),
                        "x": prop("number"),
                        "y": prop("number"),
                        "z": prop("number"),
                        "size": prop("number", "Max px (400)"),
                        "material": prop(
                            "string", nil, extra: ["enum": ["matte", "glossy", "clay"]]),
                        "confirm_paid": prop("boolean", "Set true only after user approved paying via fal.ai"),
                    ])
            ) { [unowned self] a in
                let s = try requireStore()
                var provider = try falProvider()
                var chosen3D = ImageSettings.models.model3D
                if let m = a["model"]?.string?.trimmingCharacters(in: .whitespaces).lowercased(), !m.isEmpty,
                    m != ModelCatalog.auto
                {
                    guard FalProvider.isModelID(m) else { throw ToolError("model '\(m)' isn't a fal model id") }
                    chosen3D = m
                }
                if chosen3D == ModelCatalog.auto {
                    chosen3D = ModelCatalog.pick3D(draft: a["quality"]?.string == "draft")
                }
                if let fal = provider as? FalProvider { provider = fal.modelling(with: chosen3D) }
                let model3DProvider = provider
                let made3D = ModelCatalog.entry(chosen3D).map { "\($0.label), \($0.priceNote)" } ?? chosen3D
                if model3DProvider is FalProvider {
                    try requirePaidConfirmation(tool: "model_generate", detail: made3D, args: a)
                }
                let prompt = a["prompt"]?.string, source = a["source"]?.string, name = a["name"]?.string
                guard prompt?.isEmpty == false || source?.isEmpty == false else {
                    throw ToolError("give a prompt or a source picture")
                }
                if let sid = a["scene"]?.string { _ = try s.scene(sid) }
                let r = try blocking {
                    try await ModelAI.generate(
                        prompt: prompt, source: source, name: name, store: s, provider: model3DProvider)
                }
                var lines = ["asset \(r.asset) (\(r.triangles) triangles) by \(made3D), made from \(r.reference)"]
                if let sid = a["scene"]?.string {
                    let scene = try s.scene(sid)
                    let (w, h) = s.project.size(for: scene)
                    let base = a["id"]?.string ?? ((r.asset as NSString).deletingPathExtension)
                    var node: [String: JSONValue] = [
                        "id": .string(SceneOps.uniqueId(base, in: scene)), "type": "model", "src": .string(r.asset),
                        "x": .number(a["x"]?.double ?? Double(w) / 2), "y": .number(a["y"]?.double ?? Double(h) / 2),
                        "z": .number(a["z"]?.double ?? 0), "size": .number(a["size"]?.double ?? 400),
                    ]
                    if let m = a["material"]?.string { node["material"] = .string(m) }
                    let applied = try SceneOps.apply([["op": "add", "node": .object(node)]], to: scene)
                    let saved = try saveValidated(applied.scene, store: s, expectedRev: scene.rev, summary: "add model")
                    lines.append(applyReport(saved, changed: applied.changed, store: s))
                }
                var out: [JSONValue] = []
                let r3 = try renderer()
                let table = ModelAI.turntable(r.asset, project: s.project)
                if let img = try? ContactSheet.render(
                    renderer: r3, scene: table, project: s.project, assets: s.assetsURL, times: [0, 1, 2, 3],
                    scale: 0.2),
                    let jpg = ContactSheet.jpeg(img)
                {
                    out.append(["type": "image", "data": .string(jpg.base64EncodedString()), "mimeType": "image/jpeg"])
                }
                return out + text(lines.joined(separator: "\n"))
            }
        ]
    }
}
