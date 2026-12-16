import ArclightCore
import Foundation

enum AudioReviewResponse {
    static func parse(_ json: JSONValue) throws -> String {
        if let choices = json["choices"]?.array, let first = choices.first {
            if let message = first["message"] {
                if let refusal = message["refusal"]?.string, !refusal.isEmpty {
                    throw ToolError("audio_review was refused by the model: \(refusal)")
                }
                if let content = contentText(message["content"]), !content.isEmpty { return content }
            }
            if let content = contentText(first["text"]), !content.isEmpty { return content }
        }
        if let choices = json["output"]?["choices"]?.array, let first = choices.first,
            let content = contentText(first["message"]?["content"]), !content.isEmpty
        {
            return content
        }
        if let content = contentText(json["output"]?["text"]), !content.isEmpty { return content }
        if let error = errorMessage(json) {
            throw ToolError("audio_review: \(error)")
        }
        throw ToolError("audio_review returned no review text")
    }

    static func errorMessage(_ json: JSONValue) -> String? {
        if let error = json["error"] {
            if let text = error.string, !text.isEmpty { return text }
            if let message = error["message"]?.string, !message.isEmpty { return message }
            if let code = error["code"]?.string, !code.isEmpty { return code }
        }
        if let message = json["message"]?.string, !message.isEmpty { return message }
        if let code = json["code"]?.string, !code.isEmpty { return code }
        return nil
    }

    private static func contentText(_ value: JSONValue?) -> String? {
        guard let value else { return nil }
        if let text = value.string {
            let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed.isEmpty ? nil : trimmed
        }
        if let parts = value.array {
            let chunks = parts.compactMap { part -> String? in
                if let text = part.string { return text }
                if let text = part["text"]?.string { return text }
                if let text = part["content"]?.string { return text }
                return nil
            }
            let joined = chunks.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
            return joined.isEmpty ? nil : joined
        }
        return nil
    }
}

struct AudioReviewUpload: Sendable {
    let config: AudioReviewConfig

    let clip: AudioReviewClip
    let intent: String?

    private var requestBody: JSONValue {
        var prompt = [
            "Review the supplied audio clip as a sound designer and mix engineer.",
            "Describe what is audible, any timing, balance, clarity, noise or clipping problems, and concrete fixes.",
        ]
        if let intent, !intent.isEmpty {
            prompt.append("Review focus requested by the user: \(intent)")
        }
        prompt.append(
            "Clip: \(clip.sourceLabel), \(Format.number(clip.start))–\(Format.number(clip.end))s (bounded source window)."
        )
        let text = prompt.joined(separator: "\n")
        let audio = "data:audio/wav;base64," + clip.wav.base64EncodedString()
        return [
            "model": .string(config.model),
            "messages": [
                [
                    "role": "system",
                    "content": .string(
                        "You are an audio-native reviewer. Base the review only on the supplied audio clip and do not invent visual context."
                    ),
                ],
                [
                    "role": "user",
                    "content": [
                        ["type": "text", "text": .string(text)],
                        ["type": "input_audio", "input_audio": ["data": .string(audio), "format": "wav"]],
                    ],
                ],
            ],
            "modalities": ["text"],
            "stream": false,
        ]
    }

    var authorizationDetail: String {
        let clipping = clip.clipped ? " (bounded to the end of the source)" : ""
        return """
            Exact data: \(clip.sourceLabel), \(Format.number(clip.start))–\(Format.number(clip.end))s of \(Format.number(clip.sourceDuration))s\(clipping); \(clip.sampleCount) samples mono 16-bit PCM WAV @ \(Int(AudioReviewPreparer.sampleRate)) Hz, \(clip.wav.count) bytes, SHA-256 \(clip.sha256)
            Destination provider: \(AudioReviewConfig.providerName)
            Destination model: \(config.model) (OpenAI-compatible input_audio endpoint \(config.endpoint.absoluteString))
            Review focus sent with the clip: \(intent?.debugDescription ?? "none")
            Cost caveat: uploading uses your Alibaba Token Plan; token usage may consume plan quota or incur usage charges.
            """
    }

    func send() async throws -> String {
        var request = URLRequest(url: config.endpoint)
        request.httpMethod = "POST"
        request.setValue("Bearer \(config.key)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.timeoutInterval = 120
        request.httpBody = try JSONFormat.compact().encode(requestBody)
        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await ProviderHTTP.data(for: request, session: config.session)
        } catch {
            throw ToolError(
                "\(AudioReviewConfig.providerName) audio_review request failed: \(error.localizedDescription)")
        }
        guard let http = response as? HTTPURLResponse else {
            throw ToolError("\(AudioReviewConfig.providerName) audio_review returned no HTTP response")
        }
        guard (200..<300).contains(http.statusCode) else {
            let parsed = try? JSONDecoder().decode(JSONValue.self, from: data)
            let detail =
                parsed.flatMap(AudioReviewResponse.errorMessage)
                ?? String(decoding: data.prefix(300), as: UTF8.self)
            throw ToolError(
                "\(AudioReviewConfig.providerName) audio_review returned HTTP \(http.statusCode): \(detail)")
        }
        let json: JSONValue
        do {
            json = try JSONDecoder().decode(JSONValue.self, from: data)
        } catch {
            throw ToolError("\(AudioReviewConfig.providerName) audio_review returned invalid JSON")
        }
        return try AudioReviewResponse.parse(json)
    }
}
