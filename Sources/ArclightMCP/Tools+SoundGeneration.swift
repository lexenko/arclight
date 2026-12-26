import ArclightCore
import Foundation

extension MCPServer {
    func soundGenerateTool() -> Tool {
        Tool(
            name: "sound_generate",
            description:
                "Generate AI SFX, ambience or music (fal.ai, paid; prefer bundled sound_search recordings and offline sound_phrase/sound_synth first). Pass dryRun:true for a zero-network preflight with normalized seconds, max submissions and fallback chain. One paid submission by default; automatic fallback only with fallback:true. Silent or corrupt output is rejected before saving or placing, and failures name an offline sound_phrase fallback so a scene is never left scoreless.",
            schema: schema(
                MCPServer.with(place: [
                    "kind": prop("string", nil, extra: ["enum": ["sfx", "music"]]),
                    "purpose": prop(
                        "string", "Routing and role: effect, ambience or score",
                        extra: ["enum": ["effect", "ambience", "score"]]),
                    "prompt": prop("string"),
                    "duration": prop(
                        "number",
                        "s (clamped to provider limits; kind music needs an explicit duration unless a scene cue or confirmSeconds is given)"
                    ),
                    "confirmSeconds": prop(
                        "number",
                        "Confirm an implicit music cue longer than 30 s; must cover the requested seconds"),
                    "loop": prop("boolean"),
                    "instrumental": prop("boolean"),
                    "model": prop(
                        "string", "A catalog audio model id; other fal ids need advancedModel:true"),
                    "advancedModel": prop(
                        "boolean", "Allow a non-catalog fal model id (unverified route, price unavailable)"),
                    "dryRun": prop("boolean", "Preflight only: no network, no approval, no charge"),
                    "fallback": prop(
                        "boolean",
                        "Allow automatic fallback models on request errors (each is a separate paid approval)"
                    ),
                    "maxAttempts": prop(
                        "integer", "Total paid submissions allowed, 1–4 (default 1; 2 when fallback:true)"),
                    "force": prop(
                        "boolean", "Generate anew even when the same request hash already has a saved asset"),
                    "name": prop("string"),
                ]), required: ["prompt"])
        ) { [unowned self] a in
            try generateSound(a, store: requireStore())
        }
    }

    /// Preflight and reuse must finish before looking up a provider or requesting approval.
    private func generateSound(_ a: [String: JSONValue], store s: ProjectStore) throws -> [JSONValue] {
        let (request, warning) = try generationRequest(a, store: s)
        let estimate: AudioAI.Estimate
        do { estimate = try AudioAI.preflight(request) } catch { throw soundGenerateFailure("\(error)") }
        let hash = AudioAI.requestHash(request, model: estimate.model, seconds: estimate.seconds)
        let reuse = request.force ? nil : AudioJobLedger.generation(forHash: hash, in: s)
        if a["dryRun"]?.bool == true {
            return soundEstimate(estimate, existing: reuse?.asset, musicWarning: warning)
        }

        let asset: String
        var lines: [String]
        if let reuse {
            asset = reuse.asset
            lines = [
                "asset \(info(reuse.asset, store: s)) — reused existing generation; no new charge (matching request hash \(String(hash.prefix(12)))…; pass force:true to generate a new one)"
            ]
        } else {
            let result = try submitSound(request, estimate: estimate, name: a["name"]?.string, store: s)
            asset = result.asset
            if result.reused {
                lines = [
                    "asset \(info(asset, store: s)) — reused existing generation; no new charge (pass force:true to generate a new one)"
                ]
            } else {
                lines = [
                    "asset \(info(asset, store: s)) by \(AudioCatalog.entry(result.model)?.label ?? result.model) (fal.ai, paid)"
                ]
                if !result.failed.isEmpty { lines.append("tried first: " + result.failed.joined(separator: "; ")) }
            }
        }
        let kind = request.kind
        let defaultAs = kind == .music ? "audio" : "sound"
        var placement = a
        if placement["role"] == nil {
            let resolved = estimate.purpose ?? (kind == .music ? .score : .effect)
            placement["role"] =
                resolved == .score ? "music" : (resolved == .ambience ? "ambience" : "sfx")
        }
        lines += try place(asset, placement, store: s, defaultAs: defaultAs)
        return text(lines.joined(separator: "\n"))
    }

    private func submitSound(
        _ request: AudioAI.Request, estimate: AudioAI.Estimate, name: String?, store: ProjectStore
    )
        throws -> AudioAI.Result
    {
        do {
            let provider = try authorized(
                audioProvider(), operation: "sound_generate", detail: soundApprovalDetail(estimate))
            return try blocking { try await AudioAI.generate(request, name: name, store: store, provider: provider) }
        } catch {
            throw soundGenerateFailure("\(error)")
        }
    }

    private func generationRequest(
        _ a: [String: JSONValue], store: ProjectStore
    ) throws
        -> (AudioAI.Request, warning: String?)
    {
        let purpose = try a["purpose"]?.string.map { raw in
            guard let parsed = AudioAI.Purpose(rawValue: raw) else {
                throw soundGenerateFailure("purpose must be effect, ambience or score")
            }
            return parsed
        }
        let rawKind = a["kind"]?.string
        if let rawKind, rawKind != "sfx" && rawKind != "music" {
            throw soundGenerateFailure("kind must be sfx or music")
        }
        let kind: AudioAI.Kind
        switch purpose {
        case .score: kind = .music
        case .effect: kind = .sfx
        case .ambience, nil: kind = rawKind == "music" ? .music : .sfx
        }
        let fallback = a["fallback"]?.bool == true
        let maxAttempts = try a["maxAttempts"]?.double.map { try SafeNumber.int($0, "maxAttempts", in: 1...4) }
        var r = AudioAI.Request(kind: kind, prompt: try a.str("prompt"))
        r.purpose = purpose
        r.fallback = fallback
        r.maxAttempts = maxAttempts ?? (fallback ? 2 : 1)
        r.force = a["force"]?.bool == true
        let scene: Scene?
        do { scene = try a["scene"]?.string.map { try store.scene($0) } } catch {
            throw soundGenerateFailure("\(error)")
        }
        let timing = try soundDuration(a, kind: kind, scene: scene)
        r.duration = timing.seconds
        let advanced = a["advancedModel"]?.bool == true
        r.loop = a["loop"]?.bool ?? (purpose == .ambience)
        r.instrumental = a["instrumental"]?.bool ?? true
        if let m = a["model"]?.string?.lowercased(), !m.isEmpty {
            guard FalProvider.isModelID(m) else {
                throw soundGenerateFailure("model '\(m)' isn't a fal model id")
            }
            if AudioCatalog.entry(m) == nil, !advanced {
                throw soundGenerateFailure(
                    "model '\(m)' isn't in Arclight's audio catalog (\(AudioCatalog.all.map(\.id).joined(separator: ", "))). Pass a catalog model or advancedModel:true to use an unverified endpoint (price unavailable)."
                )
            }
            r.model = m
            r.advancedModel = advanced
        }
        return (r, timing.warning)
    }

    private func soundDuration(
        _ a: [String: JSONValue], kind: AudioAI.Kind, scene: Scene?
    ) throws
        -> (seconds: Double?, warning: String?)
    {
        let duration: Double?
        let confirmation: Double?
        do {
            duration = try a["duration"]?.double.map { try SafeNumber.positive($0, "duration", max: 600) }
            confirmation = try a["confirmSeconds"]?.double.map {
                try SafeNumber.positive($0, "confirmSeconds", max: 600)
            }
        } catch {
            throw soundGenerateFailure("\(error)")
        }
        guard duration == nil, kind == .music else { return (duration, nil) }
        let dryRun = a["dryRun"]?.bool == true
        let cue = (scene?.duration ?? 0) - (a["at"]?.double ?? 0)
        guard scene != nil, cue > 0 else {
            if let confirmation { return (confirmation, nil) }
            let warning =
                "kind music has no duration and no scene cue: provider default length applies unless duration (3–600s) is supplied"
            return (nil, dryRun ? warning : nil)
        }
        guard cue > 30 else { return (cue, nil) }
        let seconds = Format.number(cue.rounded(places: 2))
        if let confirm = confirmation {
            guard confirm + 0.001 >= cue else {
                throw soundGenerateFailure(
                    "kind music without duration would request \(seconds)s (> 30s); confirmSeconds \(Format.number(confirm)) does not cover it. Pass duration or confirmSeconds ≥ \(seconds)."
                )
            }
            return (cue, nil)
        }
        guard dryRun else {
            throw soundGenerateFailure(
                "kind music without duration would request \(seconds)s (> 30s) — pass an explicit duration, or confirmSeconds ≥ \(seconds) to approve it, or dryRun:true to preflight. Nothing was requested."
            )
        }
        let warning =
            "music without duration would request \(seconds)s (> 30s): pass duration or confirmSeconds ≥ \(seconds) before a paid call"
        return (cue, warning)
    }

    private func soundEstimate(_ estimate: AudioAI.Estimate, existing: String?, musicWarning: String?) -> [JSONValue] {
        var preflight: [String: JSONValue] = [
            "dryRun": true,
            "model": .string(estimate.model),
            "purpose": .string(estimate.purpose?.rawValue ?? "voice"),
            "requestedSeconds": estimate.requestedSeconds.map { .number($0) } ?? .null,
            "normalizedSeconds": estimate.seconds.map { .number($0) } ?? .null,
            "clampedFrom": estimate.clampedFrom.map { .number($0) } ?? .null,
            "submissionsAtMost": .number(Double(estimate.submissionsAtMost)),
            "fallbackChain": .array(estimate.fallbackChain.map { .string($0) }),
            "priceNote": .string(estimate.priceNote),
            "offlineFallback": "sound_phrase",
            "existingAsset": existing.map(JSONValue.string) ?? .null,
        ]
        if let musicWarning {
            preflight["needsConfirmSeconds"] = true
            preflight["warning"] = .string(musicWarning)
        }
        if estimate.advancedModel {
            preflight["advancedWarning"] = .string(
                "advancedModel: unverified endpoint, price unavailable; catalog models are safer")
        }
        let lines = [
            "preflight (dry-run: no network, no approval, no charge):",
            compactJSON(JSONValue.object(preflight)),
            "offline first: sound_phrase (sustained voices, notes, texture) and sound_synth cost nothing; a real paid call needs the same request without dryRun:true.",
        ]
        return text(lines.joined(separator: "\n"))
    }

    private func soundApprovalDetail(_ estimate: AudioAI.Estimate) -> String {
        let seconds = estimate.seconds.map { "\(Format.number($0.rounded(places: 2)))s" } ?? "provider default duration"
        let clamped = estimate.clampedFrom.map { " (clamped from \(Format.number($0.rounded(places: 2)))s)" } ?? ""
        let chain =
            estimate.fallbackChain.isEmpty
            ? "no fallback" : "fallback " + estimate.fallbackChain.joined(separator: " → ")
        return
            "purpose \(estimate.purpose?.rawValue ?? "voice"), \(seconds)\(clamped), up to \(estimate.submissionsAtMost) paid submission(s), \(chain)"
    }

    private func soundGenerateFailure(_ message: String) -> ToolError {
        message.contains("offlineFallback") ? ToolError(message) : ToolError(message + "\n" + AudioAI.offlineFallback)
    }
}
