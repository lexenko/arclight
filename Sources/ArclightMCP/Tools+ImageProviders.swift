import ArclightCore
import ArclightPrompts
import Foundation

extension MCPServer {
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

    func imageStatusTool() -> Tool {
        Tool(
            name: "image_status",
            description:
                "List available on-device, free library, Alibaba Token Plan, and fal.ai image/3D/audio capabilities & prices.",
            schema: schema([:]), readOnly: true
        ) { [unowned self] _ in
            let fal = imageProviderOverride != nil || (ImageSettings.enabled && KeychainStore.falConfigured())
            let alibaba = ImageSettings.enabled && KeychainStore.alibabaConfigured()
            let m = ImageSettings.models
            var lines: [String] = []
            if hasNativeImageGen {
                lines.append(Prompt.text("Runtime/Tools/included-image"))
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
                "sound, free: sound_search / sound_import (local Foley, Openverse recordings and music), sound_phrase (recorded instruments or sampled gestures), sound_synth (electronic tones), voice_generate engine local (system voices), audio_analyze (beats, hits, phrases → markers)",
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
}
