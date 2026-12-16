import Foundation

public final class OpenAIChatStream: MessageStreaming, @unchecked Sendable {
    public let endpoint: URL
    let key: String
    let session: URLSession

    public init(endpoint: URL, key: String, session: URLSession = .shared) {
        self.endpoint = endpoint
        self.key = key
        self.session = session
    }

    public func buildRequest(_ body: JSONValue, beta: [String] = []) throws -> URLRequest {
        try buildRequest(body, beta: beta, options: ChatCompletionOptions())
    }

    func buildRequest(_ body: JSONValue, beta: [String], options: ChatCompletionOptions) throws -> URLRequest {
        var req = URLRequest(url: endpoint)
        req.httpMethod = "POST"
        req.timeoutInterval = 600
        req.setValue("application/json", forHTTPHeaderField: "content-type")
        req.setValue("text/event-stream", forHTTPHeaderField: "accept")
        if !key.isEmpty {
            req.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
        }
        req.httpBody = try JSONFormat.wire().encode(Self.translate(body, options: options))
        return req
    }

    public func stream(
        _ body: JSONValue, beta: [String], onEvent: @escaping @Sendable (ChatEvent) -> Void
    ) async throws -> StreamedMessage {
        var options = ChatCompletionOptions()
        while true {
            try Task.checkCancellation()
            do {
                return try await streamOnce(body, beta: beta, options: options, onEvent: onEvent)
            } catch ChatAPIError.http(400, let message) {
                let low = message.lowercased()
                if options.includeUsage && low.contains("stream_options") {
                    options.includeUsage = false
                    continue
                }
                if options.maxTokensField == "max_tokens" && low.contains("max_completion_tokens") {
                    options.maxTokensField = "max_completion_tokens"
                    continue
                }
                throw ChatAPIError.http(400, message)
            }
        }
    }

    private func streamOnce(
        _ body: JSONValue, beta: [String], options: ChatCompletionOptions,
        onEvent: @escaping @Sendable (ChatEvent) -> Void
    ) async throws -> StreamedMessage {
        let req = try buildRequest(body, beta: beta, options: options)
        do {
            let (bytes, response) = try await ProviderHTTP.bytes(for: req, session: session, allowLocalHTTP: true)
            guard let http = response as? HTTPURLResponse else {
                throw ChatAPIError.stream("the AI service returned an unexpected response")
            }
            let status = http.statusCode
            guard (200..<300).contains(status) else {
                let raw = try await Self.collect(bytes)
                if status == 401 || status == 403 {
                    throw ChatAPIError.badKey(Self.errorMessage(from: raw))
                }
                if (300..<400).contains(status) {
                    throw ChatAPIError.http(status, "redirects are not followed so the API key is not forwarded")
                }
                throw ChatAPIError.http(status, Self.errorMessage(from: raw))
            }
            var asm = OpenAIStreamAssembler()
            var pending = ""
            var errorEvent = false
            streamLoop: for try await rawLine in bytes.lines {
                try Task.checkCancellation()
                var line = rawLine
                if line.hasSuffix("\r") { line.removeLast() }
                if line.isEmpty {
                    if !pending.isEmpty {
                        let payload = pending
                        pending = ""
                        let events = try asm.feed(payload: payload, errorEvent: errorEvent)
                        for event in events { onEvent(event) }
                    }
                    errorEvent = false
                    continue
                }
                if line.hasPrefix(":") { continue }
                if line.hasPrefix("event:") {
                    let name = line.dropFirst(6).trimmingCharacters(in: .whitespaces)
                    errorEvent = name == "error"
                    continue
                }
                guard line.hasPrefix("data:") else { continue }
                var payload = String(line.dropFirst(5))
                if payload.hasPrefix(" ") { payload.removeFirst() }
                if payload.isEmpty { continue }
                if payload == "[DONE]" {
                    if !pending.isEmpty {
                        let leftover = pending
                        pending = ""
                        let events = try asm.feed(payload: leftover, errorEvent: errorEvent)
                        for event in events { onEvent(event) }
                    }
                    asm.markDone()
                    break streamLoop
                }
                pending = pending.isEmpty ? payload : pending + "\n" + payload
                if let data = pending.data(using: .utf8),
                    let json = try? JSONDecoder().decode(JSONValue.self, from: data)
                {
                    let raw = pending
                    pending = ""
                    let events = try asm.feed(json, errorEvent: errorEvent, raw: raw)
                    for event in events { onEvent(event) }
                    errorEvent = false
                }
            }
            try Task.checkCancellation()
            if !pending.isEmpty {
                let events = try asm.feed(payload: pending, errorEvent: errorEvent)
                for event in events { onEvent(event) }
            }
            guard asm.completed else {
                throw ChatAPIError.stream("the connection closed before the reply finished")
            }
            return try asm.finish()
        } catch let error as URLError where error.code == .cancelled {
            throw CancellationError()
        }
    }

    private static func collect(_ bytes: URLSession.AsyncBytes) async throws -> Data {
        var data = Data()
        for try await byte in bytes {
            try Task.checkCancellation()
            data.append(byte)
            if data.count >= 64_000 { break }
        }
        return data
    }
}
