import CoreGraphics
import Foundation
import ImageIO
import Testing

@testable import ArclightCore
@testable import ArclightMCP

struct AssetInventoryTests {
    @Test(arguments: [true, false])
    func generatedSourceProofIsChatOnly(chat: Bool) throws {
        let project = try TempProject(scenes: [ArclightCore.Scene(id: "shot")])
        defer { project.remove() }
        let server = MCPServer(projectPath: project.url.path, chat: chat)
        let provider = FakeProvider()
        server.imageProviderOverride = provider
        let tool = try #require(server.tools.first { $0.name == "image_generate" })
        let blocks = try tool.run(["prompt": "test", "place": false])
        #expect(provider.calls.count == 1)
        #expect(blocks.count == (chat ? 2 : 1))
        #expect(blocks.first?["text"]?.string?.contains(ArtDirection.sourceCheck) == chat)
        guard chat else { return }
        let bytes = try #require(blocks.last?["data"]?.string.flatMap { Data(base64Encoded: $0) })
        let source = try #require(CGImageSourceCreateWithData(bytes as CFData, nil))
        let image = try #require(CGImageSourceCreateImageAtIndex(source, 0, nil))
        #expect(max(image.width, image.height) <= 768)
        let missing = project.store.assetsURL.appendingPathComponent("missing.png")
        let fallback = server.generatedArtwork("saved", at: missing)
        #expect(fallback.count == 1 && fallback.first?["text"]?.string?.contains("saved") == true)
    }

    @Test func ordinaryImageImportDoesNotAttachPixels() throws {
        let project = try TempProject(scenes: [ArclightCore.Scene(id: "shot")])
        defer { project.remove() }
        let server = MCPServer(projectPath: project.url.path, chat: true)
        let tool = try #require(server.tools.first { $0.name == "asset_import" })
        let file = project.url.appendingPathComponent("reference.png")
        try #require(ImageData.png(FakeProvider().solid(32, 16, 1, 0, 0))).write(to: file)
        let blocks = try tool.run(["path": .string(file.path)])
        #expect(blocks.count == 1)
        #expect(blocks.first?["text"]?.string?.contains("reference.png 32x16") == true)
    }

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

    @Test func previewUsesOnlyLocalRasterAssetsInRequestedOrderWithoutEditing() throws {
        let project = try TempProject(scenes: [ArclightCore.Scene(id: "main")])
        defer { project.remove() }
        let assets = project.store.assetsURL
        let context = try #require(ImageData.context(1600, 800))
        for (i, name) in ["light.png", "dark.png"].enumerated() {
            context.setFillColor(CGColor(gray: i == 0 ? 1 : 0, alpha: 1))
            context.fill(CGRect(x: 0, y: 0, width: 1600, height: 800))
            let data = try #require(context.makeImage().flatMap(ImageData.png))
            try data.write(to: assets.appendingPathComponent(name))
        }
        try FileManager.default.createSymbolicLink(
            at: assets.appendingPathComponent("alias.png"),
            withDestinationURL: assets.appendingPathComponent("light.png"))
        try Data("invalid".utf8).write(to: assets.appendingPathComponent("broken.png"))
        let server = MCPServer(projectPath: project.url.path, chat: true)
        let tool = try #require(server.advertisedTools().first { $0.name == "asset_list" })
        #expect(tool.readOnly)
        let blocks = try tool.run(["preview": ["dark.png", "light.png"]])
        #expect(blocks.count == 2)
        #expect(blocks.first?["text"]?.string == "1  \"dark.png\"\n2  \"light.png\"")
        let bytes = try #require(blocks.last?["data"]?.string.flatMap { Data(base64Encoded: $0) })
        let source = try #require(CGImageSourceCreateWithData(bytes as CFData, nil))
        let image = try #require(CGImageSourceCreateImageAtIndex(source, 0, nil))
        #expect(image.width <= ContactSheet.maxReturnEdge && image.height <= ContactSheet.maxReturnEdge)
        let pixels = try #require(ImageData.context(image.width, image.height))
        pixels.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        let middle = try #require(
            pixels.data?.advanced(by: pixels.bytesPerRow * (image.height / 2)).assumingMemoryBound(to: UInt8.self))
        #expect(middle[image.width] < 15 && middle[3 * image.width] > 240)
        let invalid: [JSONValue] = [
            [], ["../dark.png"], ["alias.png"], ["broken.png"], ["missing.png"], [false],
            .array(Array(repeating: "dark.png", count: ContactSheet.maxFrames + 1)),
        ]
        for names in invalid {
            #expect(throws: ToolError.self) { try tool.run(["preview": names]) }
        }
        #expect(throws: ToolError.self) { try tool.run(["preview": ["light.png"], "name": "light.png"]) }
        let saved = try ProjectStore(url: project.url)
        #expect(saved.scenes == project.store.scenes)
        #expect(saved.previewDrafts.isEmpty)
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
