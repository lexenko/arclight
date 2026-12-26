import CoreGraphics
import Foundation
import Testing
import os

@testable import ArclightCore
@testable import ArclightEditor
@testable import ArclightMCP

extension CodexChatTests {
    private final class BundleAnchor {}

    @Test func mcpServerIncludesToolAnnotationsForChatAndExternalModes() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("codex-mcp-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: dir) }
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let proj = dir.appendingPathComponent("demo.arclight")
        _ = try ProjectStore.create(at: proj, name: "demo")

        let bin = URL(fileURLWithPath: Bundle(for: BundleAnchor.self).bundlePath)
            .deletingLastPathComponent().appendingPathComponent("arclight")
        try #require(FileManager.default.isExecutableFile(atPath: bin.path), "arclight binary missing next to tests")

        func listTools(chat: Bool) throws -> [JSONValue] {
            let inURL = dir.appendingPathComponent(chat ? "in-chat.jsonl" : "in-ext.jsonl")
            let outURL = dir.appendingPathComponent(chat ? "out-chat.txt" : "out-ext.txt")
            let input = """
                {"jsonrpc":"2.0","id":1,"method":"initialize","params":{"protocolVersion":"2025-06-18","capabilities":{},"clientInfo":{"name":"test","version":"1"}}}
                {"jsonrpc":"2.0","id":2,"method":"tools/list","params":{}}
                """
            try input.write(to: inURL, atomically: true, encoding: .utf8)
            FileManager.default.createFile(atPath: outURL.path, contents: nil)
            let p = Process()
            p.executableURL = bin
            p.arguments = ["mcp", "--project", proj.path] + (chat ? ["--chat"] : [])
            var env = ProcessInfo.processInfo.environment
            env["ARCLIGHT_PRESENCE_DIR"] = dir.appendingPathComponent("presence").path
            p.environment = env
            p.standardInput = try FileHandle(forReadingFrom: inURL)
            p.standardOutput = try FileHandle(forWritingTo: outURL)
            p.standardError = FileHandle.nullDevice
            try p.run()
            p.waitUntilExit()
            #expect(p.terminationStatus == 0)
            let out = try String(contentsOf: outURL, encoding: .utf8)
            let resp = try #require(
                out.split(separator: "\n").compactMap {
                    try? JSONDecoder().decode(JSONValue.self, from: Data($0.utf8))
                }.first { $0["id"]?.double == 2 })
            return try #require(resp["result"]?["tools"]?.array)
        }

        let chatTools = try listTools(chat: true)
        #expect(!chatTools.isEmpty)
        for t in chatTools {
            let ann = try #require(t["annotations"]?.object)
            #expect(ann["destructiveHint"]?.bool == false)
            #expect(ann["openWorldHint"]?.bool == false)
        }

        let extTools = try listTools(chat: false)
        let sceneGet = try #require(extTools.first { $0["name"]?.string == "scene_get" })
        let sceneCreate = try #require(extTools.first { $0["name"]?.string == "scene_create" })
        #expect(sceneGet["annotations"]?["readOnlyHint"]?.bool == true)
        #expect(sceneGet["annotations"]?["destructiveHint"]?.bool == false)
        #expect(sceneCreate["annotations"]?["readOnlyHint"]?.bool == false)
        #expect(sceneCreate["annotations"]?["destructiveHint"]?.bool == true)
        #expect(sceneCreate["annotations"]?["openWorldHint"]?.bool == false)
    }

    private final class MockImageURLProtocol: URLProtocol, @unchecked Sendable {
        nonisolated(unsafe) static var pngData: Data = Data()

        override class func canInit(with request: URLRequest) -> Bool { true }
        override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
        override func stopLoading() {}

        override func startLoading() {
            let url = request.url!
            let s = url.absoluteString
            func reply(_ code: Int, _ body: Data, _ type: String = "application/json") {
                client?.urlProtocol(
                    self,
                    didReceive: HTTPURLResponse(
                        url: url, statusCode: code, httpVersion: nil, headerFields: ["Content-Type": type])!,
                    cacheStoragePolicy: .notAllowed)
                client?.urlProtocol(self, didLoad: body)
                client?.urlProtocolDidFinishLoading(self)
            }
            if s.hasSuffix("/status") {
                reply(200, Data(#"{"status":"COMPLETED"}"#.utf8))
            } else if s.hasSuffix("/r1") {
                reply(200, Data(#"{"images":[{"url":"https://cdn.test/img.png","content_type":"image/png"}]}"#.utf8))
            } else if s.hasSuffix("img.png") {
                reply(200, Self.pngData, "image/png")
            } else if s.contains("generation") {
                reply(
                    200,
                    Data(
                        #"{"output":{"choices":[{"message":{"content":[{"image":"https://cdn.test/img.png"}]}}]}}"#
                            .utf8))
            } else {
                reply(
                    200,
                    Data(
                        #"{"request_id":"r1","status_url":"https://queue.test/fal/requests/r1/status","response_url":"https://queue.test/fal/requests/r1"}"#
                            .utf8))
            }
        }
    }

    @Test func paidFalConfirmationGateAndCodexBuiltinPreference() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("codex-gate-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: dir) }
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let proj = dir.appendingPathComponent("gate.arclight")
        _ = try ProjectStore.create(at: proj, name: "gate")

        let ctx = ImageData.context(16, 16)!
        ctx.setFillColor(CGColor(srgbRed: 0.2, green: 0.6, blue: 0.9, alpha: 1))
        ctx.fill(CGRect(x: 0, y: 0, width: 16, height: 16))
        MockImageURLProtocol.pngData = ImageData.png(ctx.makeImage()!)!

        let cfg = URLSessionConfiguration.ephemeral
        cfg.protocolClasses = [MockImageURLProtocol.self]
        let session = URLSession(configuration: cfg)

        try ImageSettings.withOverrideURL(dir.appendingPathComponent("img.json")) {

            #expect(ImageModelList.label(ModelCatalog.codexBuiltin) == "Codex built-in")
            #expect(KeychainStore.imageProvider(model: ModelCatalog.codexBuiltin) == nil)

            let server = MCPServer(projectPath: proj.path, chat: true, nativeImageGen: true)
            func run(_ name: String, _ args: [String: JSONValue]) throws -> String {
                let tool = try #require(server.tools.first { $0.name == name })
                return try tool.run(args).compactMap { $0.object?["text"]?.string }.joined(separator: "\n")
            }

            let status = try run("image_status", [:])
            #expect(status.contains("Codex's native image_gen tool"))
            #expect(status.contains("paid fal.ai policy: confirmation required"))

            var fal = FalProvider(
                key: "k-test", session: session, base: URL(string: "https://queue.test")!)
            fal.poll = 0.01
            server.imageProviderOverride = fal
            let approvals = OSAllocatedUnfairLock(initialState: 0)
            server.authorization.approve = { request in
                #expect(request.operation == "image_generate")
                return approvals.withLock {
                    $0 += 1; return $0 == 3
                }
            }
            #expect(throws: (any Error).self) {
                try run("image_generate", ["prompt": "test", "confirm_paid": true])
            }

            #expect(throws: (any Error).self) {
                try run("image_generate", ["prompt": "woodcut portrait"])
            }
            let confirmed = try run("image_generate", ["prompt": "woodcut portrait", "confirm_paid": true])
            #expect(confirmed.contains("asset gen-woodcut-portrait.png"))

            #expect(throws: (any Error).self) {
                try run("image_generate", ["prompt": "second portrait"])
            }
            #expect(approvals.withLock { $0 } == 4)

            server.imageProviderOverride = AlibabaImageProvider(
                key: "ali-k", baseURL: "https://ali.test", session: session)
            let ali = try run("image_generate", ["prompt": "alibaba ink"])
            #expect(ali.contains("asset gen-alibaba-ink.png"))

            var m = ImageSettings.models
            m.generate = ModelCatalog.codexBuiltin
            ImageSettings.models = m
            #expect(throws: (any Error).self) {
                try run("image_generate", ["prompt": "blocked by builtin pref"])
            }
        }
    }
}
