import Foundation
import Testing

@testable import ArclightCore

private final class GatewayMockStream: MessageStreaming, @unchecked Sendable {
    var replies: [Result<StreamedMessage, ChatAPIError>]
    var bodies: [JSONValue] = []
    var betas: [[String]] = []
    init(_ replies: [Result<StreamedMessage, ChatAPIError>]) { self.replies = replies }

    func stream(
        _ body: JSONValue, beta: [String], onEvent: @escaping @Sendable (ChatEvent) -> Void
    ) async throws -> StreamedMessage {
        bodies.append(body)
        betas.append(beta)
        let r = replies.removeFirst()
        if case .success(let m) = r {
            for b in m.content where b["type"]?.string == "text" {
                onEvent(.text(b["text"]?.string ?? ""))
            }
        }
        return try r.get()
    }
}

private final class GatewayMockTools: ChatToolRunner, @unchecked Sendable {
    var tools = [MCPToolInfo(name: "scene_get", description: "read", inputSchema: ["type": "object"])]
    var instructions = "GATEWAY NOTES"
    func call(_ name: String, _ arguments: [String: JSONValue]) async throws -> (content: [JSONValue], isError: Bool) {
        ([["type": "text", "text": "ok"]], false)
    }
}

private final class GatewayEvents: @unchecked Sendable {
    var all: [ChatEvent] = []
    let lock = NSLock()
    func add(_ e: ChatEvent) { lock.withLock { all.append(e) } }
}

@Suite(.serialized) struct VercelGatewayTests {
    @Test func keychainAndEnvResolution() throws {
        let saved = KeychainStore.backend
        defer { KeychainStore.backend = saved }
        let mem = KeychainStore.MemoryBackend()
        KeychainStore.backend = mem

        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("vgw-env-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let envFile = dir.appendingPathComponent("hermes.env")
        try "AI_GATEWAY_API_KEY=\"vck_hermes\"\nAI_GATEWAY_BASE_URL=https://custom.vercel.sh/v1\n".write(
            to: envFile, atomically: true, encoding: .utf8)

        #expect(
            KeychainStore.vercelGatewayKey(environment: [:], hermesEnvPath: dir.appendingPathComponent("missing"))
                == nil)
        #expect(KeychainStore.vercelGatewayKey(environment: [:], hermesEnvPath: envFile) == "vck_hermes")
        try KeychainStore.setVercelGatewayKey(" vck_keychain ")
        #expect(KeychainStore.vercelGatewayKey(environment: [:], hermesEnvPath: envFile) == "vck_keychain")
        #expect(
            KeychainStore.vercelGatewayKey(environment: ["AI_GATEWAY_API_KEY": "vck_env"], hermesEnvPath: envFile)
                == "vck_env")
        #expect(
            KeychainStore.vercelGatewayKey(
                environment: ["ARCLIGHT_AI_GATEWAY_KEY": "vck_arc", "AI_GATEWAY_API_KEY": "vck_env"],
                hermesEnvPath: envFile) == "vck_arc")
        #expect(
            KeychainStore.vercelGatewayBaseURL(environment: [:], hermesEnvPath: envFile)
                == "https://custom.vercel.sh/v1")
        #expect(
            KeychainStore.vercelGatewayBaseURL(
                environment: ["AI_GATEWAY_BASE_URL": " https://gw.example.com "], hermesEnvPath: envFile)
                == "https://gw.example.com")

        try KeychainStore.setVercelGatewayKey("   ")
        #expect(mem.values["vercel-ai-gateway"] == nil)
    }

    @Test func settingsPersistenceAndDefaultModel() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("vgw-set-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: dir) }
        ChatSettings.withOverrideURL(dir.appendingPathComponent("s.json")) {
            ChatSettings.backend = .gateway
            #expect(ChatSettings.backend == .gateway)
            #expect(ChatSettings.gatewayModel == "")
            ChatSettings.gatewayModel = " openai/gpt-5.4 "
            #expect(ChatSettings.gatewayModel == "openai/gpt-5.4")
            ChatSettings.gatewayModel = "  "
            #expect(ChatSettings.gatewayModel == "")
        }
    }

    @Test func endpointResolutionRequiresHTTPSAndStripsSuffixes() {
        #expect(
            VercelGatewayCatalog.messagesEndpoint(baseURL: nil).absoluteString
                == "https://ai-gateway.vercel.sh/v1/messages")
        #expect(
            VercelGatewayCatalog.messagesEndpoint(baseURL: "https://gw.example.com/v1").absoluteString
                == "https://gw.example.com/v1/messages")
        #expect(
            VercelGatewayCatalog.messagesEndpoint(baseURL: "https://gw.example.com/v1/messages/").absoluteString
                == "https://gw.example.com/v1/messages")
        #expect(
            VercelGatewayCatalog.modelsEndpoint(baseURL: "https://gw.example.com/v1/messages").absoluteString
                == "https://gw.example.com/v1/models")
        #expect(
            VercelGatewayCatalog.messagesEndpoint(baseURL: "http://insecure.example.com").absoluteString
                == "https://ai-gateway.vercel.sh/v1/messages")
    }

    @Test func parseCatalogFiltersTransformsAndSorts() {
        let json = """
            {
              "data": [
                {
                  "id": "anthropic/claude-opus-5.5-batch",
                  "owned_by": "anthropic",
                  "name": "Batch",
                  "type": "language",
                  "tags": ["tool-use"]
                },
                {
                  "id": "alibaba/happywan",
                  "owned_by": "alibaba",
                  "name": "HappyWan",
                  "type": "video",
                  "tags": ["vision"]
                },
                {
                  "id": "misc/no-tools",
                  "owned_by": "misc",
                  "name": "NoTools",
                  "type": "language",
                  "tags": ["reasoning"]
                },
                {
                  "id": "openai/gpt-5.4",
                  "owned_by": "openai",
                  "name": "GPT-5.4",
                  "type": "language",
                  "context_window": 1050000,
                  "max_tokens": 128000,
                  "tags": ["reasoning", "tool-use", "implicit-caching"],
                  "reasoning_options": [{"type": "effort", "values": ["low", "medium", "high"]}],
                  "pricing": {"input": "0.0000025", "output": "0.000015", "input_cache_read": "0.00000025"}
                },
                {
                  "id": "anthropic/claude-sonnet-5.5",
                  "owned_by": "anthropic",
                  "name": "Claude Sonnet 5.5",
                  "type": "language",
                  "context_window": 1000000,
                  "max_tokens": 128000,
                  "tags": ["explicit-caching", "reasoning", "tool-use"],
                  "reasoning_options": [{"type": "effort", "values": ["low", "medium", "high"]}],
                  "pricing": {"input": 0.000002, "output": 0.00001, "input_cache_read": 0.0000001, "input_cache_write": 0.0000025}
                }
              ]
            }
            """
        let parsed = VercelGatewayCatalog.parse(Data(json.utf8))
        #expect(parsed.map(\.id) == ["anthropic/claude-sonnet-5.5", "openai/gpt-5.4"])
        let sonnet = parsed[0]
        #expect(sonnet.provider == "Anthropic")
        #expect(sonnet.supportsReasoning)
        #expect(sonnet.supportsEffort)
        #expect(sonnet.supportsExplicitCaching)
        #expect(sonnet.price == ChatPricing.Price(input: 2, output: 10, cacheRead: 0.1, cacheWrite: 2.5))
        let gpt = parsed[1]
        #expect(gpt.provider == "OpenAI")
        #expect(gpt.supportsEffort)
        #expect(!gpt.supportsExplicitCaching)
        #expect(gpt.price == ChatPricing.Price(input: 2.5, output: 15, cacheRead: 0.25, cacheWrite: 0))
    }

    @Test func messagesClientBuildsGatewayAndAnthropicHeadersCorrectly() throws {
        let gwClient = MessagesAPIClient.vercelGateway(key: "vck_live", baseURL: "https://gw.example.com/v1")
        let (gwBody, gwBeta) = ChatPrompt.request(
            style: .gateway(modelID: "openai/gpt-5.4", option: nil), effort: .medium,
            system: "sys", tools: [], messages: [["role": "user", "content": "hi"]])
        let gwReq = try gwClient.buildRequest(gwBody, beta: gwBeta)
        #expect(gwReq.url?.absoluteString == "https://gw.example.com/v1/messages")
        #expect(gwReq.value(forHTTPHeaderField: "Authorization") == "Bearer vck_live")
        #expect(gwReq.value(forHTTPHeaderField: "x-api-key") == nil)
        #expect(gwReq.value(forHTTPHeaderField: "anthropic-version") == "2023-06-01")
        #expect(gwReq.value(forHTTPHeaderField: "anthropic-beta") == nil)

        let antClient = MessagesAPIClient(key: "sk-ant")
        let (antBody, antBeta) = ChatPrompt.request(
            model: .opus, effort: .medium, system: "sys", tools: [], messages: [["role": "user", "content": "hi"]])
        let antReq = try antClient.buildRequest(antBody, beta: antBeta)
        #expect(antReq.url?.absoluteString == "https://api.anthropic.com/v1/messages")
        #expect(antReq.value(forHTTPHeaderField: "x-api-key") == "sk-ant")
        #expect(antReq.value(forHTTPHeaderField: "Authorization") == nil)
        #expect(antReq.value(forHTTPHeaderField: "anthropic-version") == MessagesAPIClient.apiVersion)
        #expect(antReq.value(forHTTPHeaderField: "anthropic-beta") == "server-side-fallback-2026-07-01")
    }

    @Test func requestStyleGatewayClampsTokensAndTogglesOptionalFields() throws {
        let nonReasoning = GatewayModelOption(
            id: "deepseek/deepseek-v3.2", name: "DeepSeek V3.2", provider: "DeepSeek",
            contextWindow: 128_000, maxTokens: 8_000, supportsReasoning: false, supportsEffort: false,
            supportsExplicitCaching: false)
        let (body, beta) = ChatPrompt.request(
            style: .gateway(modelID: "deepseek/deepseek-v3.2", option: nonReasoning), effort: .high,
            system: "sys",
            tools: [MCPToolInfo(name: "scene_get", description: "read", inputSchema: ["type": "object"])],
            messages: [["role": "user", "content": "hi"]])
        #expect(beta.isEmpty)
        #expect(body["model"]?.string == "deepseek/deepseek-v3.2")
        #expect(body["max_tokens"]?.double == 8000)
        #expect(body["thinking"] == nil)
        #expect(body["output_config"] == nil)
        #expect(body["cache_control"] == nil)
        #expect(body["fallbacks"] == nil)
        let firstTool = try #require(body["tools"]?.array?.first)
        #expect(firstTool["eager_input_streaming"] == nil)
    }

    @Test func backendRelaxesUnsupportedOptionsAndComputesGatewayCost() async throws {
        var msg = StreamedMessage()
        msg.content = [["type": "text", "text": "Done."]]
        msg.stopReason = "end_turn"
        msg.model = "openai/gpt-5.4"
        msg.usage = ChatTokens(input: 100_000, output: 10_000, cacheRead: 200_000, cacheWrite: 0)

        let opt = GatewayModelOption(
            id: "openai/gpt-5.4", name: "GPT-5.4", provider: "OpenAI", contextWindow: 1_050_000, maxTokens: 128_000,
            supportsReasoning: true, supportsEffort: true, supportsExplicitCaching: false,
            price: ChatPricing.Price(input: 2.5, output: 15, cacheRead: 0.25))

        let stream = GatewayMockStream([.failure(.http(400, "thinking effort is unsupported")), .success(msg)])
        let backend = APIChatBackend(
            client: stream, runner: GatewayMockTools(), gatewayModel: "openai/gpt-5.4", effort: .medium,
            projectPath: "/p.arclight", history: [], option: opt)
        backend.retryDelays = [0, 0]

        let ev = GatewayEvents()
        try await backend.send("hello", context: nil, onEvent: { ev.add($0) })

        #expect(stream.bodies.count == 2)
        #expect(stream.bodies[0]["max_tokens"]?.double == 64000)
        #expect(stream.bodies[0]["thinking"] != nil)
        #expect(stream.bodies[1]["thinking"] == nil)
        #expect(stream.bodies[1]["output_config"] == nil)

        let usage = try #require(
            ev.all.compactMap { e -> ChatUsage? in
                if case .usage(let u) = e { return u }
                return nil
            }.first)
        #expect(usage.contextWindow == 1_050_000)
        let expectedCost = 0.1 * 2.5 + 0.01 * 15.0 + 0.2 * 0.25
        #expect(abs((usage.cost ?? 0) - expectedCost) < 1e-6)

        let limits = try #require(
            ChatLimits(
                apiHeaders: [
                    "anthropic-ratelimit-requests-limit": "100", "anthropic-ratelimit-requests-remaining": "90",
                ],
                source: .gateway))
        #expect(limits.source == .gateway)
    }
}
