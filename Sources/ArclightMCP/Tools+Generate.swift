import ArclightCore
import CoreGraphics
import Foundation
import simd

extension MCPServer {
    struct LayerHost {
        let scene: Scene
        let project: Project
        let describe: String
        let save: (_ ops: [JSONValue], _ summary: String) throws -> String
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

    func falProvider(_ operation: String) throws -> ImageProvider {
        if let p = imageProviderOverride { return try authorized(p, operation: operation) }
        guard ImageSettings.enabled, let p = KeychainStore.falProvider() else {
            throw ToolError("\(ImageAIError.noKey)")
        }
        return try authorized(p, operation: operation)
    }

    func generateProvider(
        model: String?, strategy: StyleProfile.AssetStrategy = .auto
    ) throws -> ImageProvider {
        try authorized(resolveImageProvider(model: model, strategy: strategy), operation: "image_generate")
    }

    private func resolveImageProvider(model: String?, strategy: StyleProfile.AssetStrategy) throws -> ImageProvider {
        let requested = model?.trimmingCharacters(in: .whitespaces).lowercased()
        let active = (requested?.isEmpty == false ? requested : nil) ?? ImageSettings.models.generate.lowercased()
        if active == ModelCatalog.codexBuiltin {
            throw ToolError(
                hasNativeImageGen
                    ? "Image generation is set to Codex built-in — use your native image_gen tool and save into assets/ with asset_write or asset_import instead of image_generate."
                    : "Image model is set to Codex built-in; pick an Alibaba or fal.ai model in the image menu or Settings ▸ AI."
            )
        }
        if let model = requested, !model.isEmpty, model != ModelCatalog.auto,
            !ModelCatalog.isAlibabaModel(model), !FalProvider.isModelID(model)
        {
            throw ToolError(
                "model '\(model)' isn't a supported model id (fal id like \(ModelCatalog.defaultImage), Alibaba Token Plan id like qwen-image-3.0-pro, or auto)"
            )
        }
        if let p = imageProviderOverride { return p }
        guard ImageSettings.enabled else { throw ToolError("\(ImageAIError.noKey)") }
        if let model = requested, !model.isEmpty, ModelCatalog.isAlibabaModel(model) {
            guard let p = KeychainStore.alibabaProvider(model: model) else {
                throw ToolError(
                    "Alibaba Token Plan key not found (set ALIBABA_TOKEN_PLAN_API_KEY in ~/.hermes/.env or Settings ▸ AI)."
                )
            }
            return p
        }
        if let model = requested, !model.isEmpty, model != ModelCatalog.auto {
            guard let p = KeychainStore.imageProvider(model: model) else {
                throw ToolError("\(ImageAIError.noKey)")
            }
            return p
        }
        let configured = ImageSettings.models.generate
        let alibabaModel =
            ModelCatalog.isAlibabaModel(configured) ? configured : ModelCatalog.defaultAlibabaImage
        switch strategy {
        case .freeFirst:
            if let p = KeychainStore.alibabaProvider(model: alibabaModel) { return p }
            throw ToolError(
                "asset strategy 'free-first' is set but no free image provider is available (Alibaba Token Plan key missing). Ask the user, then pass an explicit model or change asset_strategy with style_set — do not silently pay for fal.ai."
            )
        case .quality:
            if let p = KeychainStore.falProvider() { return p }
            if let p = KeychainStore.alibabaProvider(model: alibabaModel) { return p }
            throw ToolError("\(ImageAIError.noKey)")
        case .auto:
            guard let p = KeychainStore.imageProvider(model: requested) else {
                throw ToolError("\(ImageAIError.noKey)")
            }
            return p
        }
    }

    private static let hostProps: [String: JSONValue] = [
        "scene": prop("string"),
        "thumbnail": prop("string"),
        "artboard": prop("string"),
    ]

    private static func with(_ extra: [String: JSONValue]) -> [String: JSONValue] {
        hostProps.merging(extra) { _, b in b }
    }

    func generateTools() -> [Tool] {
        [
            imageStatusTool(),
            imageRemoveBgTool(),
            imageSelectSubjectTool(),
            imageGenerateTool(),
            imageFillTool(),
            imageExpandTool(),
            imageUpscaleTool(),
            imageDepthTool(),
        ]
    }

    private func imageStatusTool() -> Tool {
        Tool(
            name: "image_status",
            description:
                "List available on-device, free library, Alibaba Token Plan, and fal.ai image/3D/audio capabilities & prices.",
            schema: schema([:]), readOnly: true
        ) { [unowned self] _ in
            let fal = imageProviderOverride != nil || (ImageSettings.enabled && KeychainStore.falKey() != nil)
            let alibaba = ImageSettings.enabled && KeychainStore.alibabaKey() != nil
            let m = ImageSettings.models
            var lines: [String] = []
            if hasNativeImageGen {
                lines.append(
                    "built-in (Codex subscription): Codex's native image_gen tool is available and included in the subscription — use it for new complex illustration before composing the draft, unless the user requires another medium or disallows generation. Prefer it over paid fal.ai. Import the returned cutout with asset_import {path}."
                )
            }
            if m.generate == ModelCatalog.codexBuiltin {
                lines.append("image generation preference: Codex built-in (do not call paid fal.ai unless asked)")
            }
            lines.append(
                "paid fal.ai policy: confirmation required — Arclight asks the user in a native dialog for each call. Free/on-device, Codex built-in image_gen, and Alibaba Token Plan tools run without confirmation."
            )
            lines += [
                "on-device (Apple Vision): image_remove_bg, image_select_subject — always available",
                "free asset library (Poly Haven, CC0, no key): library_search / library_import — ready-made 3D models and tiling textures; try it before paying to generate",
                "sound, free: sound_search / sound_import (Openverse: CC sound effects and music), sound_synth (motion effects made on the device), voice_generate engine local (system voices), audio_analyze (beats, hits, phrases → markers)",
                alibaba
                    ? "Alibaba Token Plan: on — image models: alibaba/qwen-image-3.0-pro (typography, posters, layouts, photoreal), alibaba/wan2.7-image-pro (cinematic, high-detail), alibaba/wan2.7-image (fast drafts). Included in the user's Token Plan."
                    : "Alibaba Token Plan: off",
                fal
                    ? "fal.ai: on — image model \(m.generate), image → 3D \(m.model3D) (the user's choice in the chat's model menu; auto = Arclight picks from purpose), fill/expand \(m.fill), background \(m.removeBackground), upscale \(m.upscale), depth \(m.depth)"
                    : "fal.ai: off — the user can add a key in Settings ▸ AI ▸ Image generation (image_fill, image_expand, image_upscale, image_depth, model_generate need it)",
            ]
            if fal {
                lines.append(
                    "image models (price per image; pass model only when the user asked for one or the setting is auto and purpose isn't enough):\n"
                        + ModelCatalog.summary(.image))
                lines.append("3D models (price per model):\n" + ModelCatalog.summary(.model3D))
                lines.append(
                    "audio models (sound_generate, voice_generate engine fal; paid per generation, see fal.ai pricing):\n"
                        + AudioCatalog.summary)
            }
            if let s = store {
                if let style = StyleLibrary.readProject(s.url), style.assetStrategy != .auto {
                    lines.append("asset strategy: \(style.assetStrategy.rawValue) — \(style.assetStrategy.summary)")
                }
                let h = ImageAI.history(s).suffix(5)
                if !h.isEmpty {
                    lines.append("recent: " + h.map { "\($0.op) → \($0.asset)" }.joined(separator: ", "))
                }
            }
            return text(lines.joined(separator: "\n"))
        }
    }

    private func imageRemoveBgTool() -> Tool {
        Tool(
            name: "image_remove_bg",
            description: "Cut out the subject of an image layer to transparent PNG (local on-device free, or fal).",
            schema: schema(
                MCPServer.with([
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

    private func imageSelectSubjectTool() -> Tool {
        Tool(
            name: "image_select_subject",
            description: "Detect subject bounding box [x, y, w, h] in canvas px on-device.",
            schema: schema(MCPServer.with(["layer": prop("string")]), required: ["layer"]),
            readOnly: true
        ) { [unowned self] a in
            let s = try requireStore()
            let h = try layerHost(a, store: s)
            let r = try renderer()
            r.evaluator.theme = h.project.theme
            let nodes = r.evaluator.evaluate(h.scene, T: 0)
            guard let rect = try ImageAI.subjectRect(layer: try a.str("layer"), in: h.scene, store: s, nodes: nodes)
            else { return text("no subject found") }
            let v = [rect.minX, rect.minY, rect.width, rect.height].map { Int($0.rounded()) }
            return text("subject [\(v.map(String.init).joined(separator: ", "))]")
        }
    }

    private func imageGenerateTool() -> Tool {
        Tool(
            name: "image_generate",
            description:
                "Generate an image via Alibaba Token Plan or fal.ai (needs key); optionally place in scene/thumbnail. Applies the persistent project style (prompt prefix, avoid, asset strategy) unless use_style:false or explicit overrides. No text in prompt—use text layers.",
            schema: schema(
                MCPServer.with([
                    "prompt": prop("string"),
                    "width": prop("integer", "px (1280)"),
                    "height": prop("integer", "px (720)"),
                    "x": prop("number"), "y": prop("number"),
                    "seed": prop("integer"),
                    "model": prop("string"),
                    "purpose": prop(
                        "string", nil,
                        extra: ["enum": .array(ModelCatalog.Purpose.allCases.map { .string($0.rawValue) })]),
                    "transparent": prop("boolean"),
                    "quality": prop("string", "low|medium|high"),
                    "options": prop("object"),
                    "use_style": prop("boolean", "Apply the persistent project style (default true)"),
                    "prompt_prefix": prop("string", "Override the style's image prompt prefix for this call"),
                    "avoid": prop(
                        "array", "Override the style's avoid list for this call",
                        extra: ["items": ["type": "string"]]),
                    "references": prop(
                        "array",
                        "Reference image asset names in assets/ (local project files only, max 4) to condition the result; defaults to the style's references when upload_references:true",
                        extra: ["items": ["type": "string"]]),
                    "upload_references": prop(
                        "boolean",
                        "Explicit user consent to upload the reference images to the remote provider (required for fal.ai conditioning; never set without asking)"
                    ),
                ]), required: ["prompt"])
        ) { [unowned self] a in
            let s = try requireStore()
            let style = StyleLibrary.readProject(s.url)
            let strategy = a["use_style"]?.bool == false ? .auto : style?.assetStrategy ?? .auto
            let cutout = a["use_style"]?.bool != false && (style?.pipeline == .sprites || style?.pipeline == .cutouts)
            let provider = try generateProvider(model: a["model"]?.string, strategy: strategy)
            let place = a["scene"] != nil || a["thumbnail"] != nil
            let uploadReferences = a["upload_references"]?.bool ?? false
            let options = GenerateOptions(
                transparent: a["transparent"]?.bool ?? cutout, quality: a["quality"]?.string,
                purpose: a["purpose"]?.string.flatMap(ModelCatalog.Purpose.init(rawValue:)),
                extra: a["options"]?.object ?? [:], uploadReferences: uploadReferences)
            let h = place ? try layerHost(a, store: s) : nil
            let w = try SafeNumber.int(a["width"]?.double ?? 1280, "width", in: 64...4096)
            let hh = try SafeNumber.int(a["height"]?.double ?? 720, "height", in: 64...4096)
            let at: CGPoint? = a["x"]?.double.flatMap { x in a["y"]?.double.map { CGPoint(x: x, y: $0) } }
            let prompt = try a.str("prompt")
            let useStyle = a["use_style"]?.bool ?? true
            let prefixArg = a["prompt_prefix"]?.string
            let avoidArg = a["avoid"]?.array?.compactMap(\.string)
            var sentPrompt = prompt
            var styleLine = ""
            if useStyle, let style {
                sentPrompt = style.conditionedPrompt(prompt, prefix: prefixArg, avoid: avoidArg)
                let prefix = (prefixArg ?? style.promptPrefix).trimmingCharacters(in: .whitespacesAndNewlines)
                let avoid = (avoidArg ?? style.avoid).filter {
                    !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                }
                var applied: [String] = []
                if !prefix.isEmpty { applied.append("prompt prefix") }
                if !avoid.isEmpty { applied.append("avoid (\(avoid.count))") }
                if !applied.isEmpty {
                    styleLine =
                        "\nstyle: applied project " + applied.joined(separator: " + ")
                        + " (use_style:false to skip)"
                }
            } else if prefixArg != nil || avoidArg != nil {
                sentPrompt = StyleProfile().conditionedPrompt(prompt, prefix: prefixArg, avoid: avoidArg)
            }
            var refNames = a["references"]?.array?.compactMap(\.string) ?? []
            if a["references"] == nil, uploadReferences, useStyle, let style, !style.references.isEmpty {
                refNames = style.references
            }
            guard refNames.count <= 4 else { throw ToolError("at most 4 reference images per generation") }
            var references: [CGImage] = []
            for raw in refNames {
                let name = try SafeName.fileName(
                    raw.trimmingCharacters(in: .whitespacesAndNewlines), what: "reference asset")
                let url = s.assetsURL.appendingPathComponent(name)
                guard PathGuard.isInside(url, root: s.url), PathGuard.isInside(url, root: s.assetsURL),
                    FileManager.default.fileExists(atPath: url.path)
                else {
                    throw ToolError("reference '\(name)' is not an asset in this project's assets/")
                }
                references.append(try ImageData.load(url))
            }
            let seed = try a["seed"]?.double.map { try SafeNumber.int($0, "seed", in: 0...4294967295) }
            let scene = h?.scene, project = h?.project
            if uploadReferences && !refNames.isEmpty {
                try authorization.authorize(
                    .init(
                        capability: .referenceUpload, operation: "Share reference images",
                        detail: "Send " + refNames.joined(separator: ", ") + " to " + provider.name,
                        project: s.url.lastPathComponent))
            }
            let r = try blocking { [sentPrompt, references] in
                try await ImageAI.generate(
                    prompt: sentPrompt, width: w, height: hh, in: scene, project: project, store: s,
                    provider: provider, place: place, at: at, seed: seed, options: options, references: references,
                    namePrompt: prompt)
            }
            let info = rasterSummary(s.assetsURL.appendingPathComponent(r.asset))
            var report = "asset \(r.asset)\(info) — \(r.note)"
            if options.transparent && info.contains(" opaque") {
                report += "\nWarning: requested cutout is opaque. Inspect it before use."
            }
            if strategy != .auto {
                report += "\nasset strategy \(strategy.rawValue) → \(provider.name)"
            }
            report += styleLine
            if let h {
                do { report += "\n" + (try h.save(r.ops, r.summary)) } catch {
                    throw ToolError(
                        "\(report)\nPlacement failed in \(h.describe): \(error). Re-read the target and place the saved asset. Do not regenerate."
                    )
                }
            }
            return generatedArtwork(report, at: s.assetsURL.appendingPathComponent(r.asset))
        }
    }

    private func imageFillTool() -> Tool {
        Tool(
            name: "image_fill",
            description: "Generative inpaint/fill over rect [x,y,w,h] or area_layer bounds (fal.ai, paid).",
            schema: schema(
                MCPServer.with([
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
                let pts = [(b.minX, b.minY), (b.maxX, b.minY), (b.minX, b.maxY), (b.maxX, b.maxY)].map {
                    n.world * SIMD4<Float>(Float($0.0), Float($0.1), 0, 1)
                }
                let xs = pts.map { CGFloat($0.x) }, ys = pts.map { CGFloat($0.y) }
                rect = CGRect(
                    x: xs.min()!, y: ys.min()!, width: xs.max()! - xs.min()!, height: ys.max()! - ys.min()!)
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
            return text("asset \(res.asset)\n" + (try h.save(res.ops, res.summary)))
        }
    }

    private func imageExpandTool() -> Tool {
        Tool(
            name: "image_expand",
            description: "Outpaint an image layer on any side by pixel counts (fal.ai, paid).",
            schema: schema(
                MCPServer.with([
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
            return text("asset \(r.asset)\n" + (try h.save(r.ops, r.summary)))
        }
    }

    private func imageUpscaleTool() -> Tool {
        Tool(
            name: "image_upscale",
            description: "Upscale an image layer 2x–4x (fal.ai, paid).",
            schema: schema(
                MCPServer.with([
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
            return text("asset \(r.asset)\n" + (try h.save(r.ops, r.summary)))
        }
    }

    private func imageDepthTool() -> Tool {
        Tool(
            name: "image_depth",
            description: "Generate a depth map for an image layer to enable 3D parallax (fal.ai, paid).",
            schema: schema(
                MCPServer.with([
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
            return text("asset \(r.asset)\n" + (try h.save(r.ops, r.summary)))
        }
    }
}
