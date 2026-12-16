import ArclightCore
import Foundation

extension MCPServer {
    func audioReviewTool() -> Tool {
        let limit = Format.number(AudioReviewPreparer.maximumDuration)
        return Tool(
            name: "audio_review",
            description:
                "Opt-in audio-native review: uploads a bounded ≤\(limit)s local mono PCM WAV window from one asset in assets/ or a rendered scene mix to the configured Alibaba Token Plan audio-capable model using OpenAI-compatible input_audio. Requires native .audioReview approval for every upload and fails closed without configuration or consent.",
            schema: schema(
                [
                    "src": prop("string", "Audio asset name inside assets/ (not a path or URL); omit when using scene"),
                    "scene": prop("string", "Scene id to review its rendered audio mix; omit when using src"),
                    "start": prop("number", "Start time in the source in seconds (>= 0)"),
                    "duration": prop("number", "Length to review in seconds (> 0, <= \(limit))"),
                    "intent": prop("string", "Optional focus for the audio review"),
                    "model": prop(
                        "string", "Optional audio-capable model id (default \(AudioReviewConfig.defaultModel))"),
                ], required: ["start", "duration"])
        ) { [unowned self] a in
            try handleAudioReview(a)
        }
    }

    private func audioReviewConfiguration() throws -> AudioReviewConfig {
        if let loader = AudioReviewRuntime.loadConfigOverride { return try loader() }
        return try AudioReviewConfig.live()
    }

    private func handleAudioReview(_ a: [String: JSONValue]) throws -> [JSONValue] {
        func value(_ name: String) throws -> String? {
            guard let field = a[name] else { return nil }
            guard case .string(let raw) = field else { throw ToolError("'\(name)' must be text") }
            let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            return text.isEmpty ? nil : text
        }
        let source: AudioReviewSource
        switch (try value("src"), try value("scene")) {
        case (let name?, nil): source = .asset(name)
        case (nil, let id?): source = .scene(id)
        default: throw ToolError("give exactly one source: src (a file in assets/) or scene (the scene mix)")
        }
        guard case .number(let start) = a["start"] else { throw ToolError("give a numeric 'start' in seconds") }
        guard case .number(let duration) = a["duration"] else {
            throw ToolError("give a numeric 'duration' in seconds")
        }
        let intent = try value("intent")?.replacingOccurrences(of: "\0", with: "")
        guard (intent?.count ?? 0) <= 2000 else { throw ToolError("'intent' must be at most 2000 characters") }
        let base = try audioReviewConfiguration()
        let model = try value("model").map(AudioReviewConfig.validateModel) ?? base.model
        let config = base.selecting(model: model)
        let store = try requireStore()
        let clip = try source.prepare(in: store, start: start, duration: duration)

        // Authorize and send one immutable upload, even if the source changes during approval.
        let upload = AudioReviewUpload(config: config, clip: clip, intent: intent)
        try authorization.authorize(
            .init(
                capability: .audioReview, operation: "Upload audio for audio_review",
                detail: upload.authorizationDetail,
                project: store.url.lastPathComponent))
        let review = try blocking { try await upload.send() }
        var lines = [
            "audio_review — \(clip.sourceLabel) \(Format.number(clip.start))–\(Format.number(clip.end))s via \(config.model) (\(AudioReviewConfig.providerName))"
        ]
        if clip.clipped {
            lines.append(
                "note: duration was bounded to the end of the source (\(Format.number(clip.duration))s sent)")
        }
        lines.append(review)
        return text(lines.joined(separator: "\n"))
    }
}
