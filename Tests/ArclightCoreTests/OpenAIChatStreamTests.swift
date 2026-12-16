import Foundation
import Testing

@testable import ArclightCore

private final class OpenAIStreamMock: URLProtocol, @unchecked Sendable {
    struct Reply {
        var status: Int
        var headers: [String: String]
        var body: Data
    }

    struct Captured {
        var url: URL
        var headers: [String: String]
        var body: Data
    }

    nonisolated(unsafe) static var replies: [Reply] = []
    nonisolated(unsafe) static var requests: [Captured] = []

    static func set(_ replies: [Reply]) {
        self.replies = replies
        requests = []
    }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}

    override func startLoading() {
        let url = request.url!
        var headers: [String: String] = [:]
        for (key, value) in request.allHTTPHeaderFields ?? [:] { headers[key.lowercased()] = value }
        Self.requests.append(Captured(url: url, headers: headers, body: requestBody()))
        let reply =
            Self.replies.isEmpty
            ? Reply(status: 200, headers: ["Content-Type": "text/event-stream"], body: Data())
            : Self.replies.removeFirst()
        client?.urlProtocol(
            self,
            didReceive: HTTPURLResponse(
                url: url, statusCode: reply.status, httpVersion: nil, headerFields: reply.headers)!,
            cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: reply.body)
        client?.urlProtocolDidFinishLoading(self)
    }

    private func requestBody() -> Data {
        if let body = request.httpBody { return body }
        guard let stream = request.httpBodyStream else { return Data() }
        stream.open()
        defer { stream.close() }
        var data = Data()
        let size = 4096
        let buffer = UnsafeMutablePointer<UInt8>.allocate(capacity: size)
        defer { buffer.deallocate() }
        while stream.hasBytesAvailable {
            let read = stream.read(buffer, maxLength: size)
            if read <= 0 { break }
            data.append(buffer, count: read)
        }
        return data
    }
}

private final class OpenAIEventSink: @unchecked Sendable {
    private let lock = NSLock()
    private var stored: [ChatEvent] = []

    func add(_ event: ChatEvent) {
        lock.withLock { stored.append(event) }
    }

    var events: [ChatEvent] {
        lock.withLock { stored }
    }
}

private func sse(_ chunks: [String]) -> Data {
    Data(chunks.map { "data: \($0)\n\n" }.joined().utf8)
}

private func streamSession() -> URLSession {
    let configuration = URLSessionConfiguration.ephemeral
    configuration.protocolClasses = [OpenAIStreamMock.self]
    return URLSession(configuration: configuration)
}

@Suite(.serialized) struct OpenAIChatStreamTests {
    private func reply(_ chunks: [String]) -> OpenAIStreamMock.Reply {
        OpenAIStreamMock.Reply(
            status: 200, headers: ["Content-Type": "text/event-stream"], body: sse(chunks))
    }

    @Test func translatesAnthropicRequestToOpenAIFormat() throws {
        let tools = [
            MCPToolInfo(
                name: "scene_get", description: "Read scene",
                inputSchema: [
                    "type": "object",
                    "properties": ["scene": ["type": "string"]],
                ])
        ]
        let messages: [JSONValue] = [
            [
                "role": "user",
                "content": [
                    ["type": "text", "text": "look"],
                    [
                        "type": "image",
                        "source": ["type": "base64", "media_type": "image/png", "data": "AAEC"],
                    ],
                    [
                        "type": "document", "title": "brief.pdf",
                        "source": ["type": "base64", "media_type": "application/pdf", "data": "JVBERi0="],
                    ],
                ],
            ],
            [
                "role": "assistant",
                "content": [
                    ["type": "thinking", "thinking": "plan"],
                    ["type": "text", "text": "calling"],
                    ["type": "tool_use", "id": "c1", "name": "scene_get", "input": ["scene": "a"]],
                ],
            ],
            [
                "role": "user",
                "content": [
                    [
                        "type": "tool_result", "tool_use_id": "c1",
                        "content": [
                            ["type": "text", "text": "done"],
                            [
                                "type": "image",
                                "source": ["type": "base64", "media_type": "image/png", "data": "AAEC"],
                            ],
                        ],
                    ]
                ],
            ],
        ]
        let (requestBody, _) = ChatPrompt.request(
            style: .gateway(modelID: "openai/gpt-5.4", option: nil), effort: .medium, system: "SYS",
            tools: tools, messages: messages)
        let body = OpenAIChatStream.translate(requestBody)

        #expect(body["model"]?.string == "openai/gpt-5.4")
        #expect(body["stream"]?.bool == true)
        #expect(body["stream_options"]?["include_usage"]?.bool == true)
        #expect(body["max_tokens"]?.double == 16384)
        #expect(body["thinking"] == nil)
        #expect(body["output_config"] == nil)
        #expect(body["cache_control"] == nil)
        #expect(body["fallbacks"] == nil)

        let converted = try #require(body["messages"]?.array)
        #expect(converted.map { $0["role"]?.string } == ["system", "user", "assistant", "tool", "user"])
        #expect(converted[0]["content"]?.string == "SYS")

        let userParts = try #require(converted[1]["content"]?.array)
        #expect(userParts.map { $0["type"]?.string } == ["text", "image_url", "text"])
        #expect(userParts[1]["image_url"]?["url"]?.string == "data:image/png;base64,AAEC")
        #expect(userParts[2]["text"]?.string?.contains("brief.pdf") == true)

        let assistant = converted[2]
        #expect(assistant["content"]?.string == "calling")
        let call = try #require(assistant["tool_calls"]?.array?.first)
        #expect(call["id"]?.string == "c1")
        #expect(call["type"]?.string == "function")
        #expect(call["function"]?["name"]?.string == "scene_get")
        #expect(call["function"]?["arguments"]?.string == #"{"scene":"a"}"#)

        #expect(converted[3]["role"]?.string == "tool")
        #expect(converted[3]["tool_call_id"]?.string == "c1")
        #expect(converted[3]["content"]?.string == "done")

        let toolImageParts = try #require(converted[4]["content"]?.array)
        #expect(toolImageParts.count == 2)
        #expect(toolImageParts[0]["text"]?.string?.contains("c1") == true)
        #expect(toolImageParts[1]["type"]?.string == "image_url")
        #expect(toolImageParts[1]["image_url"]?["url"]?.string == "data:image/png;base64,AAEC")

        let convertedTools = try #require(body["tools"]?.array)
        #expect(convertedTools.allSatisfy { $0["type"]?.string == "function" })
        let sceneTool = try #require(convertedTools.first { $0["function"]?["name"]?.string == "scene_get" })
        #expect(sceneTool["function"]?["parameters"]?["type"]?.string == "object")
        #expect(sceneTool["function"]?["parameters"]?["properties"]?["scene"]?["type"]?.string == "string")

        let textOnly = OpenAIChatStream.translate([
            "model": "m",
            "system": "S",
            "messages": [
                ["role": "user", "content": [["type": "text", "text": "a"], ["type": "text", "text": "b"]]]
            ],
        ])
        #expect(textOnly["messages"]?.array?[1]["content"]?.string == "a\n\nb")
    }

    @Test func buildRequestAddsAuthOnlyForNonEmptyKey() throws {
        let endpoint = URL(string: "http://localhost:11434/v1/chat/completions")!
        let body: JSONValue = ["model": "m", "messages": []]
        let withKey = try OpenAIChatStream(endpoint: endpoint, key: "secret").buildRequest(body)
        #expect(withKey.url == endpoint)
        #expect(withKey.httpMethod == "POST")
        #expect(withKey.value(forHTTPHeaderField: "Authorization") == "Bearer secret")
        #expect(withKey.value(forHTTPHeaderField: "Content-Type") == "application/json")
        let withoutKey = try OpenAIChatStream(endpoint: endpoint, key: "").buildRequest(body)
        #expect(withoutKey.value(forHTTPHeaderField: "Authorization") == nil)
    }

    @Test func streamsThinkingTextUsageAndFinish() async throws {
        OpenAIStreamMock.set([
            reply([
                #"{"id":"c1","model":"test-model","choices":[{"index":0,"delta":{"role":"assistant","reasoning_content":"Weigh"}}]}"#,
                #"{"id":"c1","choices":[{"index":0,"delta":{"content":"Hel"}}]}"#,
                #"{"id":"c1","choices":[{"index":0,"delta":{"content":"lo"}}]}"#,
                #"{"id":"c1","choices":[{"index":0,"delta":{},"finish_reason":"stop"}]}"#,
                #"{"id":"c1","model":"test-model","choices":[],"usage":{"prompt_tokens":12,"completion_tokens":3,"prompt_tokens_details":{"cached_tokens":5}}}"#,
                "[DONE]",
            ])
        ])
        let stream = OpenAIChatStream(
            endpoint: URL(string: "http://localhost:11434/v1/chat/completions")!, key: "", session: streamSession())
        let sink = OpenAIEventSink()
        let message = try await stream.stream(
            ["model": "local-model", "messages": [["role": "user", "content": "hi"]]], beta: []
        ) { sink.add($0) }

        #expect(sink.events == [.thinking("Weigh"), .text("Hel"), .text("lo")])
        #expect(message.stopReason == "end_turn")
        #expect(message.model == "test-model")
        #expect(message.usage == ChatTokens(input: 7, output: 3, cacheRead: 5, cacheWrite: 0))
        #expect(message.content.count == 2)
        #expect(message.content[0]["type"]?.string == "thinking")
        #expect(message.content[0]["thinking"]?.string == "Weigh")
        #expect(message.content[1]["type"]?.string == "text")
        #expect(message.content[1]["text"]?.string == "Hello")

        let request = try #require(OpenAIStreamMock.requests.first)
        #expect(request.url.absoluteString == "http://localhost:11434/v1/chat/completions")
        #expect(request.headers["authorization"] == nil)
        #expect(request.headers["content-type"] == "application/json")
        let sent = try JSONDecoder().decode(JSONValue.self, from: request.body)
        #expect(sent["model"]?.string == "local-model")
        #expect(sent["stream"]?.bool == true)
        #expect(sent["messages"]?.array?.last?["content"]?.string == "hi")
    }

    @Test func assemblesFragmentedParallelToolCalls() async throws {
        OpenAIStreamMock.set([
            reply([
                #"{"id":"c1","choices":[{"index":0,"delta":{"tool_calls":[{"index":0,"id":"call_a","type":"function","function":{"name":"scene","arguments":"{\"sce"}}]}}]}"#,
                #"{"id":"c1","choices":[{"index":0,"delta":{"tool_calls":[{"index":1,"id":"call_b","type":"function","function":{"name":"render_","arguments":"{\"scale\":"}}]}}]}"#,
                #"{"id":"c1","choices":[{"index":0,"delta":{"tool_calls":[{"index":0,"function":{"name":"_get","arguments":"ne\":\"a\"}"}},{"index":1,"function":{"name":"frames","arguments":"0.25}"}}]}}]}"#,
                #"{"id":"c1","choices":[{"index":0,"delta":{},"finish_reason":"tool_calls"}]}"#,
                "[DONE]",
            ])
        ])
        let stream = OpenAIChatStream(
            endpoint: URL(string: "https://api.openai.com/v1/chat/completions")!, key: "k", session: streamSession())
        let message = try await stream.stream(["model": "m", "messages": []], beta: []) { _ in }

        #expect(message.stopReason == "tool_use")
        #expect(message.invalidToolInputs.isEmpty)
        let calls = message.content.filter { $0["type"]?.string == "tool_use" }
        #expect(calls.count == 2)
        #expect(calls[0]["id"]?.string == "call_a")
        #expect(calls[0]["name"]?.string == "scene_get")
        #expect(calls[0]["input"] == ["scene": "a"])
        #expect(calls[1]["id"]?.string == "call_b")
        #expect(calls[1]["name"]?.string == "render_frames")
        #expect(calls[1]["input"] == ["scale": 0.25])
        #expect(OpenAIStreamMock.requests.first?.headers["authorization"] == "Bearer k")
    }

    @Test func lengthFinishInvalidatesEveryToolCall() async throws {
        OpenAIStreamMock.set([
            reply([
                #"{"id":"c1","choices":[{"index":0,"delta":{"tool_calls":[{"index":0,"id":"call_cut","type":"function","function":{"name":"scene_get","arguments":"{\"scene\":\"a\"}"}}]}}]}"#,
                #"{"id":"c1","choices":[{"index":0,"delta":{},"finish_reason":"length"}]}"#,
                "[DONE]",
            ])
        ])
        let stream = OpenAIChatStream(
            endpoint: URL(string: "https://api.openai.com/v1/chat/completions")!, key: "k", session: streamSession())
        let message = try await stream.stream(["model": "m", "messages": []], beta: []) { _ in }

        #expect(message.stopReason == "max_tokens")
        #expect(message.invalidToolInputs == ["call_cut"])
        let call = try #require(message.content.first { $0["type"]?.string == "tool_use" })
        #expect(call["input"] == [:])
    }

    @Test func mapsContentFilterToRefusal() async throws {
        OpenAIStreamMock.set([
            reply([
                #"{"id":"c1","choices":[{"index":0,"delta":{"content":"I can't"},"finish_reason":"content_filter"}]}"#,
                "[DONE]",
            ])
        ])
        let stream = OpenAIChatStream(
            endpoint: URL(string: "https://api.openai.com/v1/chat/completions")!, key: "k", session: streamSession())
        let message = try await stream.stream(["model": "m", "messages": []], beta: []) { _ in }
        #expect(message.stopReason == "refusal")
        #expect(message.stopDetails?["category"]?.string == "content_filter")
    }

    @Test func prematureCloseDoesNotReturnTruncatedToolCalls() async throws {
        OpenAIStreamMock.set([
            reply([
                #"{"id":"c1","choices":[{"index":0,"delta":{"tool_calls":[{"index":0,"id":"call_cut","type":"function","function":{"name":"scene_get","arguments":"{\"sce"}}]}}]}"#
            ])
        ])
        let stream = OpenAIChatStream(
            endpoint: URL(string: "https://api.openai.com/v1/chat/completions")!, key: "k", session: streamSession())
        await #expect(throws: ChatAPIError.stream("the connection closed before the reply finished")) {
            _ = try await stream.stream(["model": "m", "messages": []], beta: []) { _ in }
        }
    }

    @Test func surfacesHTTPAndStreamErrors() async throws {
        OpenAIStreamMock.set([
            OpenAIStreamMock.Reply(
                status: 401, headers: ["Content-Type": "application/json"],
                body: Data(#"{"error":{"message":"bad key"}}"#.utf8))
        ])
        let stream = OpenAIChatStream(
            endpoint: URL(string: "https://api.openai.com/v1/chat/completions")!, key: "k", session: streamSession())
        await #expect(throws: ChatAPIError.badKey("bad key")) {
            _ = try await stream.stream(["model": "m", "messages": []], beta: []) { _ in }
        }

        OpenAIStreamMock.set([
            reply([#"{"error":{"message":"upstream down","type":"server_error"}}"#])
        ])
        await #expect(throws: ChatAPIError.stream("upstream down")) {
            _ = try await stream.stream(["model": "m", "messages": []], beta: []) { _ in }
        }
    }

    @Test func redirectsAreNotFollowed() async throws {
        OpenAIStreamMock.set([
            OpenAIStreamMock.Reply(
                status: 302, headers: ["Location": "https://evil.test/collect"],
                body: Data())
        ])
        let stream = OpenAIChatStream(
            endpoint: URL(string: "https://api.openai.com/v1/chat/completions")!, key: "secret",
            session: streamSession())
        await #expect(
            throws: ChatAPIError.http(302, "redirects are not followed so the API key is not forwarded")
        ) {
            _ = try await stream.stream(["model": "m", "messages": []], beta: []) { _ in }
        }
        #expect(OpenAIStreamMock.requests.count == 1)
        #expect(OpenAIStreamMock.requests.first?.url.host == "api.openai.com")
        #expect(OpenAIStreamMock.requests.first?.headers["authorization"] == "Bearer secret")

        let guardDelegate = RejectRedirects()
        let response = HTTPURLResponse(
            url: URL(string: "https://api.openai.com/v1/chat/completions")!, statusCode: 302, httpVersion: nil,
            headerFields: ["Location": "https://evil.test/collect"])!
        let task = URLSession(configuration: .ephemeral).dataTask(
            with: URL(string: "https://api.openai.com/v1/chat/completions")!)
        var forwarded: URLRequest? = URLRequest(url: URL(string: "https://evil.test/collect")!)
        guardDelegate.urlSession(
            .shared, task: task, willPerformHTTPRedirection: response,
            newRequest: URLRequest(url: URL(string: "https://evil.test/collect")!)
        ) { forwarded = $0 }
        #expect(forwarded == nil)
    }

    @Test func retriesWithoutUnsupportedRequestParameters() async throws {
        OpenAIStreamMock.set([
            OpenAIStreamMock.Reply(
                status: 400, headers: ["Content-Type": "application/json"],
                body: Data(#"{"error":{"message":"Unknown parameter: stream_options"}}"#.utf8)),
            OpenAIStreamMock.Reply(
                status: 400, headers: ["Content-Type": "application/json"],
                body: Data(
                    #"{"error":{"message":"Unsupported parameter: 'max_tokens' is not supported with this model. Use 'max_completion_tokens' instead."}}"#
                        .utf8)),
            reply([
                #"{"id":"c1","choices":[{"index":0,"delta":{"content":"ok"},"finish_reason":"stop"}]}"#,
                "[DONE]",
            ]),
        ])
        let stream = OpenAIChatStream(
            endpoint: URL(string: "https://api.openai.com/v1/chat/completions")!, key: "k", session: streamSession())
        let message = try await stream.stream(
            ["model": "m", "max_tokens": 100, "messages": []], beta: []
        ) { _ in }
        #expect(message.content.first?["text"]?.string == "ok")
        #expect(OpenAIStreamMock.requests.count == 3)
        let bodies = try OpenAIStreamMock.requests.map {
            try JSONDecoder().decode(JSONValue.self, from: $0.body)
        }
        #expect(bodies[0]["stream_options"]?["include_usage"]?.bool == true)
        #expect(bodies[0]["max_tokens"]?.double == 100)
        #expect(bodies[1]["stream_options"] == nil)
        #expect(bodies[1]["max_tokens"]?.double == 100)
        #expect(bodies[2]["stream_options"] == nil)
        #expect(bodies[2]["max_tokens"] == nil)
        #expect(bodies[2]["max_completion_tokens"]?.double == 100)
    }

    @Test func cancelledTaskStopsBeforeSendingRequest() async throws {
        OpenAIStreamMock.set([
            reply([
                #"{"id":"c1","choices":[{"index":0,"delta":{"content":"late"},"finish_reason":"stop"}]}"#,
                "[DONE]",
            ])
        ])
        let stream = OpenAIChatStream(
            endpoint: URL(string: "https://api.openai.com/v1/chat/completions")!, key: "k", session: streamSession())
        let task = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            return try await stream.stream(["model": "m", "messages": []], beta: []) { _ in }
        }
        await #expect(throws: CancellationError.self) { try await task.value }
        #expect(OpenAIStreamMock.requests.isEmpty)
    }
}

extension OpenAIChatStreamTests {
    @Test func modelDiscoveryUsesMatchingServer() async throws {
        OpenAIStreamMock.set([
            .init(
                status: 200, headers: ["Content-Type": "application/json"],
                body: Data(#"{"data":[{"id":"z"},{"id":"a"},{"id":"z"}]}"#.utf8))
        ])
        let e = try #require(ChatEndpoint(kind: .openRouter))
        let ids = try await e.models(key: "test-token", session: streamSession())
        #expect(ids == ["a", "z"])
        #expect(OpenAIStreamMock.requests.first?.url.absoluteString == "https://openrouter.ai/api/v1/models")
        #expect(OpenAIStreamMock.requests.first?.headers["authorization"] == "Bearer test-token")
    }

    @Test func incompleteOrMalformedCallsCannotRun() throws {
        var a = OpenAIStreamAssembler()
        _ = try a.feed([
            "choices": [
                ["delta": ["tool_calls": [["index": 0, "function": ["name": "scene_apply", "arguments": "{}"]]]]]
            ]
        ])
        a.markDone()
        #expect(throws: ChatAPIError.self) { try a.finish() }
        var b = OpenAIStreamAssembler()
        #expect(throws: ChatAPIError.self) { try b.feed(["choices": [["delta": ["tool_calls": [["index": 1e40]]]]]]) }
    }
}

extension OpenAIChatStreamTests {
    @Test func editorToolResultReturnsToTheModel() async throws {
        final class SceneRunner: ChatToolRunner, @unchecked Sendable {
            let tools = [MCPToolInfo(name: "scene_get", description: "Read a scene", inputSchema: ["type": "object"])]
            let instructions = "Read the scene"
            func call(
                _ name: String, _ arguments: [String: JSONValue]
            ) async throws -> (content: [JSONValue], isError: Bool) {
                #expect(name == "scene_get" && arguments["scene"] == "a")
                return ([["type": "text", "text": "scene a rev 7"]], false)
            }
        }
        OpenAIStreamMock.set([
            reply([
                #"{"choices":[{"delta":{"tool_calls":[{"index":0,"id":"read-a","function":{"name":"scene_get","arguments":"{\"scene\":\"a\"}"}}]},"finish_reason":"tool_calls"}]}"#,
                "[DONE]",
            ]),
            reply([#"{"choices":[{"delta":{"content":"Revision seven."},"finish_reason":"stop"}]}"#, "[DONE]"]),
        ])
        let e = try #require(ChatEndpoint(kind: .ollama, model: "llama"))
        let client = OpenAIChatStream(endpoint: try #require(e.url), key: "", session: streamSession())
        let b = APIChatBackend(
            client: client, runner: SceneRunner(), gatewayModel: e.model, effort: .medium, projectPath: "/test",
            history: [])
        let sink = OpenAIEventSink()
        try await b.send("Read scene a", context: nil) { sink.add($0) }
        #expect(sink.events.contains(.text("Revision seven.")))
        #expect(OpenAIStreamMock.requests.count == 2)
        let data = try #require(OpenAIStreamMock.requests.last?.body)
        let messages = try JSONDecoder().decode(JSONValue.self, from: data)["messages"]?.array
        let result = try #require(messages?.last)
        #expect(result["role"] == "tool")
        #expect(result["tool_call_id"] == "read-a")
        #expect(result["content"] == "scene a rev 7")
    }
}
