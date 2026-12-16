import CoreGraphics
import Foundation
import Testing

@testable import ArclightCore
@testable import ArclightMCP

struct AssetInventoryTests {
    @Test func inspectCutoutAndReferences() throws {
        var scene = ArclightCore.Scene(id: "first")
        scene.nodes = [Node(id: "art", type: "image", props: ["src": .value("sprite.png")])]
        let project = try TempProject(scenes: [scene])
        defer { project.remove() }
        let server = MCPServer(projectPath: project.url.path)
        func run(_ name: String, _ args: [String: JSONValue]) throws -> String {
            let tool = try #require(server.tools.first { $0.name == name })
            return try tool.run(args).compactMap { $0.object?["text"]?.string }.joined()
        }
        let ctx = try #require(ImageData.context(20, 10))
        ctx.setFillColor(CGColor(gray: 0, alpha: 1))
        ctx.fill(CGRect(x: 3, y: 6, width: 5, height: 3))
        let data = try #require(ctx.makeImage().flatMap(ImageData.png))
        let write = try run("asset_write", ["name": "sprite.png", "base64": .string(data.base64EncodedString())])
        #expect(write.contains("20x10 transparency bounds=[3,1,5,3]"))
        let link = project.store.assetsURL.appendingPathComponent("link.png")
        try FileManager.default.createSymbolicLink(
            at: link, withDestinationURL: project.store.assetsURL.appendingPathComponent("sprite.png"))
        let list = try run("asset_list", [:])
        #expect(list.contains("sprite.png") && list.contains("scenes=first") && list.contains("origin=\"write\""))
        #expect(!list.contains("link.png") && !list.contains("bounds="))
        #expect(try run("asset_list", ["name": "sprite.png"]).contains("bounds=[3,1,5,3]"))
        #expect(throws: (any Error).self) { try run("asset_list", ["name": "../project.json"]) }
        #expect(throws: (any Error).self) { try run("asset_list", ["name": "link.png"]) }
    }

    @Test func conflictPreservesImageAndConcurrentChange() throws {
        let project = try TempProject(scenes: [ArclightCore.Scene(id: "shot")])
        defer { project.remove() }
        let server = MCPServer(projectPath: project.url.path)
        let provider = FakeProvider()
        provider.onGenerate = {
            var edited = try project.store.scene("shot")
            edited.duration = 17
            try project.store.save(scene: edited)
        }
        server.imageProviderOverride = provider
        let tool = try #require(server.tools.first { $0.name == "image_generate" })
        do {
            _ = try tool.run(["scene": "shot", "prompt": "test", "transparent": true])
            Issue.record("A stale scene should fail placement")
        } catch {
            let message = String(describing: error)
            #expect(message.contains("gen-test.png") && message.contains("Placement failed"))
            #expect(message.contains("opaque"))
        }
        let saved = try ProjectStore(url: project.url).scene("shot")
        #expect(saved.duration == 17 && saved.nodes.isEmpty)
        #expect(
            FileManager.default.fileExists(atPath: project.store.assetsURL.appendingPathComponent("gen-test.png").path))
        #expect(provider.calls.count == 1)
    }
}

extension AssetInventoryTests {
    @Test func handoffCarriesChoiceReferencesAndAssetResultsOnly() throws {
        var chat = ChatTranscript()
        chat.apply(.toolStart(id: "a", name: "asset_write", input: "private-binary-input"))
        chat.apply(.toolEnd(id: "a", ok: true, summary: "src: atlas.png", image: nil))
        chat.apply(
            .choice(
                ChatChoice(
                    id: "look", stage: .look, question: "Choose",
                    options: [
                        .init(id: "x", title: "Print", visual: .init(scene: "approved-draft")),
                        .init(id: "y", title: "Metal", visual: .init(scene: "rejected-draft")),
                    ], answer: .init(picked: ["x"]))))
        let summary = try #require(chat.handoff(excluding: "look"))
        #expect(summary.contains("approved-draft") && summary.contains("atlas.png"))
        #expect(!summary.contains("private-binary-input") && !summary.contains("rejected-draft"))
    }

    @Test func guideIsCompactByDefault() throws {
        let server = MCPServer(projectPath: nil)
        let tool = try #require(server.tools.first { $0.name == "guide" })
        let index = try #require(try tool.run([:]).first?.object?["text"]?.string)
        #expect(index.contains("sound") && index.count < 1024)
        #expect(try tool.run(["topic": "all"]).first?.object?["text"]?.string == Guide.all)
    }
}
