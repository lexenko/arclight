import CoreGraphics
import Foundation
import Testing

@testable import ArclightCore
@testable import ArclightMCP

/// Captures POST bodies so tests can prove what was (or was not) uploaded.
final class GenMock: URLProtocol, @unchecked Sendable {
    nonisolated(unsafe) static var posts: [String] = []
    nonisolated(unsafe) static var bodies: [String: Data] = [:]
    nonisolated(unsafe) static var reject: Set<String> = []
    nonisolated(unsafe) static var png = Data()

    static func reset() {
        posts = []; bodies = [:]; reject = []; png = Data()
    }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}

    override func startLoading() {
        let u = request.url!.absoluteString
        func reply(_ code: Int, _ body: Data, _ type: String = "application/json") {
            client?.urlProtocol(
                self,
                didReceive: HTTPURLResponse(
                    url: request.url!, statusCode: code, httpVersion: nil, headerFields: ["Content-Type": type])!,
                cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: body)
            client?.urlProtocolDidFinishLoading(self)
        }
        if request.httpMethod == "POST" {
            Self.posts.append(u)
            Self.bodies[u] = requestBody()
            if u.contains("alibaba.test") {
                reply(
                    200,
                    Data(
                        #"{"output":{"choices":[{"message":{"content":[{"image":"https://cdn.test/out.png"}]}}]}}"#
                            .utf8))
            } else if GenMock.reject.contains(where: { u.hasSuffix("/" + $0) }) {
                reply(
                    422,
                    Data(#"{"detail":[{"loc":["body","image_urls"],"msg":"references not supported"}]}"#.utf8))
            } else {
                reply(
                    200,
                    Data(
                        #"{"request_id":"r1","status_url":"https://queue.test/fal-ai/x/requests/r1/status","response_url":"https://queue.test/fal-ai/x/requests/r1"}"#
                            .utf8))
            }
        } else if u.hasSuffix("/status") {
            reply(200, Data(#"{"status":"COMPLETED"}"#.utf8))
        } else if u.hasSuffix("/r1") {
            reply(200, Data(#"{"images":[{"url":"https://cdn.test/out.png"}]}"#.utf8))
        } else {
            reply(200, GenMock.png, "image/png")
        }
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

final class StyleFake: ImageProvider, @unchecked Sendable {
    var name: String { "style-fake" }
    var lastPrompt = ""
    var lastOptions = GenerateOptions()
    var lastRefs: [CGImage] = []
    var opaqueCutout = false

    func generate(prompt: String, width: Int, height: Int, seed: Int?) async throws -> CGImage {
        try await generate(prompt: prompt, width: width, height: height, seed: seed, options: GenerateOptions()).image
    }

    func generate(
        prompt: String, width: Int, height: Int, seed: Int?, options: GenerateOptions
    ) async throws -> GeneratedImage {
        try await generate(
            prompt: prompt, width: width, height: height, seed: seed, options: options, references: [])
    }

    func generate(
        prompt: String, width: Int, height: Int, seed: Int?, options: GenerateOptions, references: [CGImage]
    ) async throws -> GeneratedImage {
        lastPrompt = prompt; lastOptions = options; lastRefs = references
        return GeneratedImage(image: solid(width, height, 0.2, 0.3, 0.8), model: "fake/model")
    }

    func fill(image: CGImage, mask: CGImage, prompt: String, seed: Int?) async throws -> CGImage {
        throw ImageAIError.unsupported("style-fake")
    }

    func removeBackground(image: CGImage) async throws -> CGImage {
        solid(image.width, image.height, 0.2, 0.3, 0.8, alpha: opaqueCutout ? 1 : 0.5)
    }

    func upscale(image: CGImage, factor: Int) async throws -> CGImage {
        throw ImageAIError.unsupported("style-fake")
    }
}

private func solid(_ w: Int, _ h: Int, _ r: CGFloat, _ g: CGFloat, _ b: CGFloat, alpha: CGFloat = 1) -> CGImage {
    let ctx = ImageData.context(w, h)!
    ctx.setFillColor(CGColor(srgbRed: r, green: g, blue: b, alpha: alpha))
    ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))
    return ctx.makeImage()!
}

@Suite(.serialized) struct StyleGenerationTests {
    private func session() -> URLSession {
        let c = URLSessionConfiguration.ephemeral
        c.protocolClasses = [GenMock.self]
        return URLSession(configuration: c)
    }

    @Test func stylePersistsAssetStrategyAndComposesPrompts() throws {
        let tp = try TempProject("style-strategy")
        defer { tp.remove() }

        let old = try JSONDecoder().decode(StyleProfile.self, from: Data(#"{"name":"Old"}"#.utf8))
        #expect(old.assetStrategy == .auto)

        var strategyOnly = StyleProfile()
        strategyOnly.assetStrategy = .freeFirst
        #expect(!strategyOnly.isEmpty)
        try StyleLibrary.writeProject(strategyOnly, project: tp.url)
        let back = try #require(StyleLibrary.readProject(tp.url))
        #expect(back.assetStrategy == .freeFirst)
        #expect(back.promptBlock(projectAssetsURL: tp.store.assetsURL).contains("Asset strategy: free-first"))

        let libDir = FileManager.default.temporaryDirectory.appendingPathComponent("style-libs-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: libDir) }
        try StyleLibrary.withOverrideLibraryDir(libDir) {
            var named = back
            named.name = "Free First"
            let saved = try StyleLibrary.saveToLibrary(named, fromProject: tp.url)
            #expect(saved.assetStrategy == .freeFirst)
            let tp2 = try TempProject("style-strategy-2")
            defer { tp2.remove() }
            let applied = try StyleLibrary.applyToProject(saved.id, store: tp2.store)
            #expect(applied.style.assetStrategy == .freeFirst)
            #expect(StyleLibrary.readProject(tp2.url)?.assetStrategy == .freeFirst)
        }

        let style = StyleProfile(avoid: ["neon", "  ", "flat clipart"], promptPrefix: "ink woodcut")
        #expect(style.conditionedPrompt("a cat") == "ink woodcut\na cat\nAvoid: neon; flat clipart")
        #expect(style.conditionedPrompt("a cat", prefix: "") == "a cat\nAvoid: neon; flat clipart")
        #expect(style.conditionedPrompt("a cat", prefix: "noir", avoid: []) == "noir\na cat")
        #expect(StyleProfile().conditionedPrompt("a cat") == "a cat")
    }

    @Test func falReferenceConditioningNeedsConsentAndSupport() async throws {
        GenMock.reset()
        GenMock.png = ImageData.png(solid(64, 64, 1, 0, 0))!
        let fal = FalProvider(key: "k", session: session(), base: URL(string: "https://queue.test")!)
        let ref = solid(8, 8, 0, 1, 0)

        await #expect(throws: ImageAIError.self) {
            _ = try await fal.generate(
                prompt: "x", width: 64, height: 64, seed: nil,
                options: GenerateOptions(uploadReferences: false), references: [ref])
        }
        #expect(GenMock.posts.isEmpty, "no submission or upload without consent")

        let g = try await fal.generate(
            prompt: "x", width: 64, height: 64, seed: nil,
            options: GenerateOptions(uploadReferences: true), references: [ref])
        #expect(g.model == "bytedance/seedream/v5.5/edit")
        let body = try #require(GenMock.bodies["https://queue.test/bytedance/seedream/v5.5/edit"])
        let json = try JSONDecoder().decode(JSONValue.self, from: body)
        #expect(json["image_urls"]?.array?.count == 1)
        #expect(json["image_urls"]?.array?.first?.string?.hasPrefix("data:image/png;base64,") == true)

        GenMock.reset()
        GenMock.png = ImageData.png(solid(64, 64, 1, 0, 0))!
        let draft = try await fal.generate(
            prompt: "x", width: 64, height: 64, seed: nil,
            options: GenerateOptions(purpose: .draft, uploadReferences: true), references: [ref])
        #expect(draft.model == "bytedance/seedream/v5.5/edit", "auto switches to a reference-capable model")
        #expect(draft.warnings.contains { $0.contains("auto picked") })

        GenMock.reset()
        GenMock.png = ImageData.png(solid(64, 64, 1, 0, 0))!
        let explicit = try await fal.generating(with: "fal-ai/z-image/turbo").generate(
            prompt: "x", width: 64, height: 64, seed: nil,
            options: GenerateOptions(uploadReferences: true), references: [ref])
        #expect(explicit.model == "fal-ai/z-image/turbo")
        #expect(explicit.warnings.contains { $0.contains("can't condition") })
        let body2 = try #require(GenMock.bodies["https://queue.test/fal-ai/z-image/turbo"])
        let json2 = try JSONDecoder().decode(JSONValue.self, from: body2)
        #expect(json2["image_urls"] == nil, "unsupported model must not receive reference uploads")

        GenMock.reset()
        GenMock.png = ImageData.png(solid(64, 64, 1, 0, 0))!
        GenMock.reject = ["bytedance/seedream/v5.5/edit"]
        let fellBack = try await fal.generate(
            prompt: "x", width: 64, height: 64, seed: nil,
            options: GenerateOptions(uploadReferences: true), references: [ref])
        #expect(fellBack.model == "fal-ai/flux-2-pro/edit", "fallback stays reference-capable while conditioning")
        #expect(fellBack.failed.count == 1)
        let body3 = try #require(GenMock.bodies["https://queue.test/fal-ai/flux-2-pro/edit"])
        let json3 = try JSONDecoder().decode(JSONValue.self, from: body3)
        #expect(json3["image_urls"]?.array?.count == 1)
    }

    @Test func alibabaSurfacesCutoutFailuresAndReferenceLimits() async throws {
        GenMock.reset()
        GenMock.png = ImageData.png(solid(64, 64, 0, 0, 1))!
        var provider = AlibabaImageProvider(
            key: "k", model: "alibaba/qwen-image-3.0-pro", baseURL: "https://alibaba.test", session: session())
        provider.cutout = { _ in throw ImageAIError.failed("no subject found in the picture") }
        let g = try await provider.generate(
            prompt: "x", width: 512, height: 512, seed: nil, options: GenerateOptions(transparent: true))
        #expect(g.warnings.contains { $0.contains("background removal failed") && $0.contains("opaque") })

        provider.cutout = { img in img }
        let ok = try await provider.generate(
            prompt: "x", width: 512, height: 512, seed: nil, options: GenerateOptions(transparent: true))
        #expect(ok.warnings.isEmpty)

        let ref = solid(8, 8, 0, 1, 0)
        let conditioned = try await provider.generate(
            prompt: "x", width: 512, height: 512, seed: nil,
            options: GenerateOptions(uploadReferences: true), references: [ref])
        #expect(conditioned.warnings.contains { $0.contains("can't condition") })
        let body = try #require(GenMock.bodies.first { $0.key.contains("alibaba.test") }?.value)
        let json = try JSONDecoder().decode(JSONValue.self, from: body)
        let content = json["input"]?["messages"]?.array?.first?["content"]?.array
        #expect(content?.count == 1 && content?.first?["text"] != nil, "no reference image uploaded to Alibaba")

        let tp = try TempProject("alibaba-note")
        defer { tp.remove() }
        provider.cutout = { _ in throw ImageAIError.failed("no subject found in the picture") }
        let r = try await ImageAI.generate(
            prompt: "x", width: 512, height: 512, in: nil, project: nil, store: tp.store, provider: provider,
            place: false, options: GenerateOptions(transparent: true))
        #expect(r.note.contains("background removal failed"), "ImageAI note surfaces provider warnings")
    }

    @Test func mcpImageGenerateAppliesStyleReferencesAndStrategy() throws {
        let tp = try TempProject("style-gen")
        defer { tp.remove() }
        try ImageData.png(solid(16, 16, 0.9, 0.4, 0.1))!.write(
            to: tp.store.assetsURL.appendingPathComponent("ref.png"))
        var scene = ArclightCore.Scene(id: "s", duration: 1)
        scene.nodes = [Node(id: "photo", type: "image", props: ["src": .value("ref.png")])]
        try tp.store.save(scene: scene)

        let server = MCPServer(projectPath: tp.url.path)
        func run(_ n: String, _ a: [String: JSONValue]) throws -> String {
            try server.tools.first { $0.name == n }!.run(a).compactMap { $0.object?["text"]?.string }.joined()
        }
        let fake = StyleFake()
        server.imageProviderOverride = fake
        server.authorization.approve = { _ in true }

        _ = try run(
            "style_set",
            [
                "prompt_prefix": "ink woodcut", "avoid": ["neon"], "asset_strategy": "free-first",
                "add_reference": "ref.png",
            ])
        #expect(try run("style_get", [:]).contains("Asset strategy: free-first"))
        #expect(try run("image_status", [:]).contains("asset strategy: free-first"))

        let out = try run("image_generate", ["prompt": "a cat"])
        #expect(fake.lastPrompt == "ink woodcut\na cat\nAvoid: neon")
        #expect(out.contains("gen-a-cat.png"), "asset name comes from the user prompt, not the style prefix")
        #expect(out.contains("style: applied project prompt prefix + avoid (1)"))
        #expect(out.contains("asset strategy free-first → style-fake"))

        _ = try run("image_generate", ["prompt": "a dog", "use_style": false])
        #expect(fake.lastPrompt == "a dog")

        _ = try run("image_generate", ["prompt": "a bird", "prompt_prefix": "noir", "avoid": ["color"]])
        #expect(fake.lastPrompt == "noir\na bird\nAvoid: color")

        _ = try run("image_generate", ["prompt": "a fish", "references": ["ref.png"], "upload_references": true])
        #expect(fake.lastRefs.count == 1 && fake.lastOptions.uploadReferences)

        _ = try run("image_generate", ["prompt": "a fox", "upload_references": true])
        #expect(fake.lastRefs.count == 1, "consented style references condition by default")

        _ = try run("image_generate", ["prompt": "a bear"])
        #expect(fake.lastRefs.isEmpty, "no reference upload without consent")

        server.authorization.approve = { _ in false }
        #expect(throws: (any Error).self) {
            try run("image_generate", ["prompt": "x", "references": ["ref.png"], "upload_references": true])
        }
        server.authorization.approve = { _ in true }

        #expect(throws: (any Error).self) {
            try run("image_generate", ["prompt": "x", "references": ["../secret.png"]])
        }
        #expect(throws: (any Error).self) {
            try run("image_generate", ["prompt": "x", "references": ["https://evil.test/x.png"]])
        }
        #expect(throws: (any Error).self) {
            try run("image_generate", ["prompt": "x", "references": ["/etc/passwd"]])
        }
        #expect(throws: (any Error).self) {
            try run("image_generate", ["prompt": "x", "references": ["missing.png"]])
        }
        #expect(throws: (any Error).self) { try run("style_set", ["asset_strategy": "yolo"]) }

        fake.opaqueCutout = true
        let bg = try run("image_remove_bg", ["scene": "s", "layer": "photo", "engine": "fal"])
        #expect(bg.contains("Warning: background removal left an opaque image"))
    }

    @Test func strategyRoutingAndPerJobApproval() throws {
        let saved = KeychainStore.backend
        defer { KeychainStore.backend = saved }
        let mem = KeychainStore.MemoryBackend()
        KeychainStore.backend = mem
        let tp = try TempProject("strategy-route")
        defer { tp.remove() }
        let server = MCPServer(projectPath: tp.url.path)

        mem.values["alibaba-token-plan"] = "ak"
        KeychainStore.backend = mem
        let free = try server.generateProvider(model: nil, strategy: .freeFirst)
        #expect(free.name == "Alibaba Token Plan")

        try KeychainStore.setFalKey("fk")
        let explicit = try server.generateProvider(model: "fal-ai/z-image/turbo", strategy: .freeFirst)
        #expect(explicit.name == "fal.ai", "an explicit model overrides free-first")
        let quality = try server.generateProvider(model: nil, strategy: .quality)
        #expect(quality.name == "fal.ai")

        if ProcessInfo.processInfo.environment["FAL_KEY"] == nil
            && ProcessInfo.processInfo.environment["ARCLIGHT_FAL_KEY"] == nil
        {
            try KeychainStore.setFalKey(nil)
            let qualityFallback = try server.generateProvider(model: nil, strategy: .quality)
            #expect(qualityFallback.name == "Alibaba Token Plan")
            if KeychainStore.alibabaKey() == nil {
                #expect(throws: (any Error).self) { try server.generateProvider(model: nil, strategy: .freeFirst) }
            }
        }

        GenMock.reset()
        GenMock.png = ImageData.png(solid(64, 64, 1, 0, 0))!
        let fal = FalProvider(key: "fk", session: session(), base: URL(string: "https://queue.test")!)
        server.imageProviderOverride = fal
        func run(_ n: String, _ a: [String: JSONValue]) throws -> String {
            try server.tools.first { $0.name == n }!.run(a).compactMap { $0.object?["text"]?.string }.joined()
        }
        final class Counter: @unchecked Sendable { var n = 0 }
        let approvals = Counter()
        server.authorization.approve = { _ in
            approvals.n += 1; return true
        }
        _ = try run("image_generate", ["prompt": "one"])
        _ = try run("image_generate", ["prompt": "two"])
        #expect(approvals.n == 2, "paid approval is requested per job, never cached")
        server.authorization.approve = { _ in false }
        #expect(throws: (any Error).self) { try run("image_generate", ["prompt": "three"]) }
    }
}
