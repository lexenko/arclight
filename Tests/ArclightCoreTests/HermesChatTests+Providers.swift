import Foundation
import Testing

@testable import ArclightCore

extension HermesChatTests {
    @Test func nonHTTPSImageDownloadIsRejected() async {
        await #expect(throws: ImageAIError.self) {
            _ = try await ImageHTTP.download("http://insecure.example/out.png", session: .shared, provider: "test")
        }
    }

    @Test func hermesPromptBlocksKeepDistinctPDFPaths() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("hermes-pdfs-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let p1 = dir.appendingPathComponent("first.pdf")
        let p2 = dir.appendingPathComponent("second.pdf")
        try Data("%PDF-1.4\n".utf8).write(to: p1)
        try Data("%PDF-1.4\n".utf8).write(to: p2)
        let a1 = ChatAttachment(name: "first.pdf", kind: .pdf, path: p1.path, size: 9)
        let a2 = ChatAttachment(name: "second.pdf", kind: .pdf, path: p2.path, size: 9)
        let blocks = HermesChatBackend.promptBlocks("compare", attachments: [a1, a2], context: nil, systemPrompt: nil)
        let texts = blocks.compactMap { $0["text"]?.string }
        #expect(texts.contains("[Attached PDF file at \(p1.path)]"))
        #expect(texts.contains("[Attached PDF file at \(p2.path)]"))
    }

    @Test func hermesSettingsAndPresenceDisplayName() {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("hermes-settings-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: dir) }
        ChatSettings.withOverrideURL(dir.appendingPathComponent("s.json")) {
            ChatSettings.backend = .hermes
            #expect(ChatSettings.backend == .hermes)
            ChatSettings.hermesPath = "/custom/hermes"
            #expect(ChatSettings.hermesPath == "/custom/hermes")
            ChatSettings.hermesPath = ""
            #expect(ChatSettings.hermesPath == "")
            ChatSettings.hermesModel = "alibaba-token-plan:qwen4-max"
            #expect(ChatSettings.hermesModel == "alibaba-token-plan:qwen4-max")
            ChatSettings.hermesModel = ""
            #expect(ChatSettings.hermesModel == "")
            ChatSettings.backend = .cli
            #expect(ChatSettings.backend == .cli)
        }

        let snap = HermesModelCatalog.parse([
            "currentModelId": "alibaba-token-plan:deepseek-v4.1-flash-1017",
            "availableModels": [
                [
                    "modelId": "alibaba-token-plan:qwen4-max",
                    "name": "Alibaba Cloud (Token Plan) · qwen4-max",
                    "description": "Provider: Alibaba Cloud (Token Plan)",
                ],
                [
                    "modelId": "alibaba-token-plan:deepseek-v4.1-flash-1017",
                    "name": "Alibaba Cloud (Token Plan) · deepseek-v4.1-flash-1017",
                    "description": "Provider: Alibaba Cloud (Token Plan) • current",
                ],
            ],
        ])
        #expect(snap.current == "alibaba-token-plan:deepseek-v4.1-flash-1017")
        #expect(snap.models.count == 2)
        #expect(snap.models[0].shortName == "qwen4-max")
        #expect(snap.models[0].provider == "Alibaba Cloud (Token Plan)")
        #expect(snap.models[1].provider == "Alibaba Cloud (Token Plan)")
        #expect(HermesModelOption.shortId("alibaba-token-plan:qwen4-max") == "qwen4-max")

        #expect(AgentPresence.displayName("hermes-agent") == "Hermes")
        #expect(AgentPresence.displayName("hermes") == "Hermes")
    }

    @Test func alibabaImageProviderCatalogSizingAndEnvKey() throws {
        #expect(ModelCatalog.isAlibabaModel("alibaba/qwen-image-3.0-pro"))
        #expect(ModelCatalog.isAlibabaModel("qwen-image-3.0-pro"))
        #expect(ModelCatalog.isAlibabaModel("wan2.7-image"))
        #expect(ModelCatalog.isAlibabaModel("wan2.7-image-pro"))
        #expect(!ModelCatalog.isAlibabaModel("fal-ai/flux-2-pro"))

        #expect(AlibabaImageProvider.apiModelName("alibaba/qwen-image-3.0-pro") == "qwen-image-3.0-pro")
        #expect(
            AlibabaImageProvider.resolveEndpoint(
                baseURL: "https://token-plan.ap-southeast-1.maas.aliyuncs.com/compatible-mode/v1"
            ).absoluteString
                == "https://token-plan.ap-southeast-1.maas.aliyuncs.com/api/v1/services/aigc/multimodal-generation/generation"
        )
        #expect(
            AlibabaImageProvider.resolveEndpoint(
                baseURL: "http://evil.example"
            ).absoluteString
                == "https://token-plan.ap-southeast-1.maas.aliyuncs.com/api/v1/services/aigc/multimodal-generation/generation"
        )
        #expect(AlibabaImageProvider.sizeParameter(model: "wan2.7-image", width: 1024, height: 1024) == "1K")
        #expect(AlibabaImageProvider.sizeParameter(model: "wan2.7-image-pro", width: 1920, height: 1080) == "2K")
        #expect(
            AlibabaImageProvider.sizeParameter(model: "qwen-image-3.0-pro", width: 1024, height: 1024) == "1024*1024")

        let response: JSONValue = [
            "output": [
                "choices": [
                    ["message": ["content": [["type": "image", "image": "https://example.com/gen.png"]]]]
                ]
            ]
        ]
        #expect(AlibabaImageProvider.imageURL(in: response) == "https://example.com/gen.png")

        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("alibaba-env-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let envFile = dir.appendingPathComponent(".env")
        try "ALIBABA_TOKEN_PLAN_API_KEY=\"sk-sp-test-123\"\n".write(to: envFile, atomically: true, encoding: .utf8)
        let saved = KeychainStore.backend
        defer { KeychainStore.backend = saved }
        let counting = CountingKeychain()
        KeychainStore.backend = counting
        #expect(!KeychainStore.falConfigured(environment: [:]))
        #expect(KeychainStore.falConfigured(environment: ["FAL_KEY": "test"]))
        #expect(KeychainStore.alibabaConfigured(environment: [:], hermesEnvPath: envFile))
        try counting.write("fal", "test")
        #expect(KeychainStore.falConfigured(environment: [:]))
        try counting.write("fal", nil)
        #expect(counting.reads.isEmpty)
        #expect(KeychainStore.alibabaKey(environment: [:], hermesEnvPath: envFile) == "sk-sp-test-123")
        #expect(counting.reads.isEmpty)
        if KeychainStore.alibabaKey() != nil {
            _ = KeychainStore.hasAnyImageKey
            #expect(!counting.reads.contains("fal"))
        }
    }
}

private final class CountingKeychain: KeychainStore.Backend {
    var reads: [String] = []
    private var store: [String: String] = [:]
    func contains(_ account: String) -> Bool { store[account] != nil }
    func read(_ account: String) -> String? {
        reads.append(account)
        return store[account]
    }
    func write(_ account: String, _ value: String?) throws {
        if let value { store[account] = value } else { store.removeValue(forKey: account) }
    }
}
