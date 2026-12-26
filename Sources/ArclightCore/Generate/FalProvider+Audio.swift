/// Wire fields for the supported fal endpoints. Model selection and limits live in AudioCatalog.
extension AudioCatalog {
    static func input(model: String, _ r: AudioAI.Request) -> [String: JSONValue] {
        let seconds = timing(r.duration, model: model).seconds
        var b: [String: JSONValue] = [:]
        if model.contains("sound-effects") {
            b["text"] = .string(r.prompt)
            if r.duration != nil, let seconds {
                b["duration_seconds"] = .number(seconds)
            }
            if r.loop { b["loop"] = true }
            b["output_format"] = "mp3_44100_128"
        } else if model.contains("elevenlabs/music") {
            b["prompt"] = .string(r.prompt)
            if r.duration != nil, let seconds {
                b["music_length_ms"] = .number((seconds * 1000).rounded())
            }
            b["force_instrumental"] = .bool(r.instrumental)
        } else if model.contains("stable-audio") {
            b["prompt"] = .string(r.prompt + (r.instrumental ? ", instrumental" : ""))
            if let seconds { b["seconds_total"] = .number(seconds.rounded()) }
        } else if model.contains("tts") {
            b["text"] = .string(r.prompt)
            if let v = r.voice, !v.isEmpty { b["voice"] = .string(v) }
            if let s = r.speed { b["speed"] = .number(min(1.2, max(0.7, s))) }
            if let l = r.language, !l.isEmpty { b["language_code"] = .string(l) }
        } else {
            b["prompt"] = .string(r.prompt)
            if let d = r.duration { b["duration"] = .number(d) }
        }
        return b
    }

    static func audioURL(in v: JSONValue) -> String? {
        v["audio"]?["url"]?.string ?? v["audio"]?.string ?? v["audio_file"]?["url"]?.string
            ?? v["audio_url"]?["url"]?.string ?? v["audio_url"]?.string
    }
}

extension FalProvider: AudioProvider {
    public func audio(_ r: AudioAI.Request) async throws -> GeneratedAudio {
        var p = self
        p.timeout = max(timeout, r.kind == .music ? 600 : 240)
        let queue = try AudioCatalog.queue(for: r)
        var failed: [String] = []
        var lastError: Error?
        for model in queue {
            do {
                let result = try await p.result(model, AudioCatalog.input(model: model, r))
                guard let url = AudioCatalog.audioURL(in: result) else {
                    throw ImageAIError.failed("fal.ai: no audio in the result")
                }
                return GeneratedAudio(data: try await p.download(url), model: model, failed: failed)
            } catch let e as ImageAIError {
                guard case .http(let code, let body) = e, Self.isRequestError(code) else { throw e }
                failed.append("\(model): HTTP \(code) \(Self.reason(body))")
                lastError = e
            }
        }
        throw lastError ?? ImageAIError.failed("fal.ai: no audio model to try")
    }
}
