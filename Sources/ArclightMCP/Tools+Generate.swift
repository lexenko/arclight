import ArclightCore
import CoreGraphics
import Foundation

extension MCPServer {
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

    private func imageGenerateTool() -> Tool {
        Tool(
            name: "image_generate",
            description:
                "Generate an image via Alibaba Token Plan or fal.ai (needs key); optionally place in scene/thumbnail. Applies the persistent project style (prompt prefix, avoid, asset strategy) unless use_style:false or explicit overrides. No text in prompt—use text layers.",
            schema: schema(
                MCPServer.layerFields([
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
            try generateImage(a)
        }
    }

    private func generateImage(_ a: [String: JSONValue]) throws -> [JSONValue] {
        let s = try requireStore()
        let style = a["use_style"]?.bool == false ? nil : StyleLibrary.readProject(s.url)
        let strategy = style?.assetStrategy ?? .auto
        let cutout = style?.pipeline == .sprites || style?.pipeline == .cutouts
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
        let (sentPrompt, styleLine) = Self.imagePrompt(prompt, options: a, style: style)
        let (refNames, references) = try imageReferences(a, style: style, upload: uploadReferences, store: s)
        let seed = try a["seed"]?.double.map { try SafeNumber.int($0, "seed", in: 0...4294967295) }
        let scene = h?.scene, project = h?.project
        if uploadReferences && !refNames.isEmpty {
            try authorization.authorize(
                .init(
                    capability: .referenceUpload, operation: "Share reference images",
                    detail: "Send " + refNames.joined(separator: ", ") + " to " + provider.name,
                    project: s.url.lastPathComponent))
        }
        let r = try blocking {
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

    private static func imagePrompt(
        _ prompt: String, options a: [String: JSONValue], style: StyleProfile?
    ) -> (text: String, note: String) {
        let prefixArg = a["prompt_prefix"]?.string
        let avoidArg = a["avoid"]?.array?.compactMap(\.string)
        guard let style else {
            if prefixArg == nil && avoidArg == nil { return (prompt, "") }
            return (StyleProfile().conditionedPrompt(prompt, prefix: prefixArg, avoid: avoidArg), "")
        }
        let details = style.promptDetails(prompt, prefix: prefixArg, avoid: avoidArg)
        var applied: [String] = []
        if details.hasPrefix { applied.append("prompt prefix") }
        if details.avoidCount > 0 { applied.append("avoid (\(details.avoidCount))") }
        guard !applied.isEmpty else { return (details.text, "") }
        return (
            details.text, "\nstyle: applied project " + applied.joined(separator: " + ") + " (use_style:false to skip)"
        )
    }

    private func imageReferences(
        _ a: [String: JSONValue], style: StyleProfile?, upload: Bool, store s: ProjectStore
    ) throws -> (names: [String], images: [CGImage]) {
        var refNames = a["references"]?.array?.compactMap(\.string) ?? []
        if a["references"] == nil, upload, let style, !style.references.isEmpty {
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
        return (refNames, references)
    }
}
