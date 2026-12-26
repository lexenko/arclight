import ArclightCore
import CoreGraphics
import Foundation

extension MCPServer {
    struct LayerHost {
        let scene: Scene
        let project: Project
        let describe: String
        let save: (_ ops: [JSONValue], _ summary: String) throws -> String

        func apply(_ result: ImageAI.Result) throws -> [JSONValue] {
            text("asset \(result.asset)\n" + (try save(result.ops, result.summary)))
        }
    }

    func layerHost(_ a: [String: JSONValue], store s: ProjectStore) throws -> LayerHost {
        if let pid = a["thumbnail"]?.string {
            let p = try s.thumbnail(pid)
            guard let ab = p.artboard(a["artboard"]?.string) else {
                throw ToolError("no artboard '\(a["artboard"]?.string ?? "")' in thumbnail \(pid)")
            }
            return LayerHost(
                scene: ab.asScene(thumbnail: p.id, rev: p.rev), project: s.project.rendering(p),
                describe: "\(p.id)/\(ab.id)"
            ) { [unowned self] ops, summary in
                guard !ops.isEmpty else { return "" }
                let r = try ThumbnailOps.apply(ops, to: p, artboard: ab.id)
                let saved = try saveValidated(r.thumbnail, store: s, expectedRev: p.rev, summary: summary)
                return thumbnailReport(saved, changed: r.changed, store: s)
            }
        }
        let scene = try s.scene(try a.str("scene"))
        return LayerHost(scene: scene, project: s.project, describe: scene.id) { [unowned self] ops, summary in
            guard !ops.isEmpty else { return "" }
            let r = try SceneOps.apply(ops, to: scene)
            let saved = try saveValidated(r.scene, store: s, expectedRev: scene.rev, summary: summary)
            return applyReport(saved, changed: r.changed, store: s)
        }
    }

    private static let hostProps: [String: JSONValue] = [
        "scene": prop("string"),
        "thumbnail": prop("string"),
        "artboard": prop("string"),
    ]

    static func layerFields(_ extra: [String: JSONValue]) -> [String: JSONValue] {
        hostProps.merging(extra) { _, b in b }
    }

    func imageRemoveBgTool() -> Tool {
        Tool(
            name: "image_remove_bg",
            description: "Cut out the subject of an image layer to transparent PNG (local on-device free, or fal).",
            schema: schema(
                MCPServer.layerFields([
                    "layer": prop("string"),
                    "engine": prop("string", nil, extra: ["enum": ["local", "fal"]]),
                ]), required: ["layer"])
        ) { [unowned self] a in
            let s = try requireStore()
            let h = try layerHost(a, store: s)
            let engine = ImageAI.CutoutEngine(rawValue: a["engine"]?.string ?? "local") ?? .local
            let fal = engine == .fal ? try falProvider("image_remove_bg") : nil
            let layer = try a.str("layer")
            let scene = h.scene
            let r = try blocking {
                try await ImageAI.removeBackground(layer: layer, in: scene, store: s, engine: engine, fal: fal)
            }
            let info = rasterSummary(s.assetsURL.appendingPathComponent(r.asset))
            var report = "asset \(r.asset)\(info)"
            if info.contains(" opaque") {
                report += "\nWarning: background removal left an opaque image. Inspect it before use."
            }
            return text(report + "\n" + (try h.save(r.ops, r.summary)))
        }
    }

    func imageSelectSubjectTool() -> Tool {
        Tool(
            name: "image_select_subject",
            description: "Detect subject bounding box [x, y, w, h] in canvas px on-device.",
            schema: schema(MCPServer.layerFields(["layer": prop("string")]), required: ["layer"]),
            readOnly: true
        ) { [unowned self] a in
            let s = try requireStore()
            let h = try layerHost(a, store: s)
            let r = try renderer()
            r.evaluator.theme = h.project.theme
            let nodes = r.evaluator.evaluate(h.scene, T: 0)
            guard let rect = try ImageAI.subjectRect(layer: try a.str("layer"), in: h.scene, store: s, nodes: nodes)
            else { return text("no subject found") }
            let v = try [rect.minX, rect.minY, rect.width, rect.height].map { value -> Int in
                guard let pixel = Int(exactly: value.rounded()) else {
                    throw ToolError("Subject bounds are outside the pixel range.")
                }
                return pixel
            }
            return text("subject [\(v.map(String.init).joined(separator: ", "))]")
        }
    }

    func imageFillTool() -> Tool {
        Tool(
            name: "image_fill",
            description: "Generative inpaint/fill over rect [x,y,w,h] or area_layer bounds (fal.ai, paid).",
            schema: schema(
                MCPServer.layerFields([
                    "prompt": prop("string"),
                    "rect": prop("array", "[x,y,w,h]", extra: ["items": ["type": "number"]]),
                    "area_layer": prop("string"),
                    "above": prop("string"),
                ]), required: ["prompt"])
        ) { [unowned self] a in
            let s = try requireStore()
            let h = try layerHost(a, store: s)
            let provider = try falProvider("image_fill")
            let r = try renderer()
            var rect: CGRect
            if let v = a["rect"]?.doubles, v.count == 4 {
                rect = CGRect(x: v[0], y: v[1], width: v[2], height: v[3])
            } else if let lid = a["area_layer"]?.string {
                r.evaluator.theme = h.project.theme
                guard let n = r.evaluator.evaluate(h.scene, T: 0).first(where: { $0.node.id == lid }),
                    let b = r.localBounds(n)
                else { throw ToolError("no bounds for layer '\(lid)'") }
                rect = M.transformRect(b, matrix: n.world)
            } else {
                throw ToolError("give rect [x,y,w,h] or area_layer")
            }
            let prompt = try a.str("prompt")
            let scene = h.scene, project = h.project, above = a["above"]?.string, area = rect
            let res = try blocking {
                try await ImageAI.fill(
                    rect: area, prompt: prompt, in: scene, project: project, store: s, renderer: r,
                    provider: provider, above: above)
            }
            return try h.apply(res)
        }
    }

    func imageExpandTool() -> Tool {
        Tool(
            name: "image_expand",
            description: "Outpaint an image layer on any side by pixel counts (fal.ai, paid).",
            schema: schema(
                MCPServer.layerFields([
                    "layer": prop("string"),
                    "left": prop("integer", "px"), "top": prop("integer", "px"),
                    "right": prop("integer", "px"), "bottom": prop("integer", "px"),
                    "prompt": prop("string"),
                ]), required: ["layer"])
        ) { [unowned self] a in
            let s = try requireStore()
            let h = try layerHost(a, store: s)
            let provider = try falProvider("image_expand")
            func side(_ k: String) throws -> Int { try SafeNumber.int(a[k]?.double ?? 0, k, in: 0...4096) }
            let (l, t, rr, b) = (try side("left"), try side("top"), try side("right"), try side("bottom"))
            let layer = try a.str("layer"), prompt = a["prompt"]?.string ?? "", scene = h.scene
            let r = try blocking {
                try await ImageAI.expand(
                    layer: layer, in: scene, store: s, left: l, top: t, right: rr, bottom: b, prompt: prompt,
                    provider: provider)
            }
            return try h.apply(r)
        }
    }

    func imageUpscaleTool() -> Tool {
        Tool(
            name: "image_upscale",
            description: "Upscale an image layer 2x–4x (fal.ai, paid).",
            schema: schema(
                MCPServer.layerFields([
                    "layer": prop("string"), "factor": prop("integer", "2–4"),
                ]), required: ["layer"])
        ) { [unowned self] a in
            let s = try requireStore()
            let h = try layerHost(a, store: s)
            let provider = try falProvider("image_upscale")
            let f = try SafeNumber.int(a["factor"]?.double ?? 2, "factor", in: 2...4)
            let layer = try a.str("layer"), scene = h.scene
            let r = try blocking {
                try await ImageAI.upscale(layer: layer, in: scene, store: s, factor: f, provider: provider)
            }
            return try h.apply(r)
        }
    }

    func imageDepthTool() -> Tool {
        Tool(
            name: "image_depth",
            description: "Generate a depth map for an image layer to enable 3D parallax (fal.ai, paid).",
            schema: schema(
                MCPServer.layerFields([
                    "layer": prop("string"),
                    "amount": prop("number", "Depth px"),
                ]), required: ["layer"])
        ) { [unowned self] a in
            let s = try requireStore()
            let h = try layerHost(a, store: s)
            let provider = try falProvider("image_depth")
            let amount = a["amount"]?.double
            if let amount, !(amount.isFinite && amount >= 0 && amount <= 100_000) {
                throw ToolError("amount must be 0–100000 px")
            }
            let layer = try a.str("layer"), scene = h.scene
            let r = try blocking {
                try await ImageAI.depth(layer: layer, in: scene, store: s, provider: provider, amount: amount)
            }
            return try h.apply(r)
        }
    }
}
