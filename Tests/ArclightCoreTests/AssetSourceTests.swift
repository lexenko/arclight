import AppKit
import Foundation
import Testing

@testable import ArclightCore
@testable import ArclightMCP

@Suite(.serialized) struct AssetSourceTests {
    @Test func imageScopeOnlyRecognizesDirectGeneratedFiles() throws {
        let box = try TempProject()
        defer { box.remove() }
        let home = box.url.resolvingSymlinksInPath()
        let session = UUID().uuidString.lowercased()
        let folder = home.appendingPathComponent(".codex/generated_images/" + session)
        let fm = FileManager.default
        try fm.createDirectory(at: folder, withIntermediateDirectories: true)
        let file = folder.appendingPathComponent("exec-\(UUID().uuidString).png")
        try Self.pngData().write(to: file)
        #expect(AuthorizationPolicy.imageSession(for: file, home: home) == session)
        #expect(AuthorizationPolicy.imageSession(for: file, home: folder) == nil)
        for name in ["image.png", "exec-invalid.png", "exec-\(UUID().uuidString).txt"] {
            let other = folder.appendingPathComponent(name)
            try fm.copyItem(at: file, to: other)
            #expect(AuthorizationPolicy.imageSession(for: other, home: home) == nil)
        }
        let link = folder.appendingPathComponent("exec-\(UUID().uuidString).png")
        try fm.createSymbolicLink(at: link, withDestinationURL: file)
        #expect(AuthorizationPolicy.imageSession(for: link, home: home) == nil)
        try fm.removeItem(at: link)
        try fm.linkItem(at: file, to: link)
        #expect(AuthorizationPolicy.imageSession(for: link, home: home) == nil)
    }

    @Test(arguments: [false, true])
    func playbackPreparesUpcomingImageWithoutChangingLiveCache(indexed: Bool) async throws {
        let box = try TempProject()
        defer { box.remove() }
        let assets = box.store.assetsURL
        let src = "next.png"
        // 8×4, 4-bit palette PNG. The left half is red, the right half blue.
        let palettePNG = try #require(
            Data(
                base64Encoded:
                    "iVBORw0KGgoAAAANSUhEUgAAAAgAAAAEBAMAAABB42PDAAAABlBMVEX/AAAAAP9sof2OAAAAD0lEQVR4nGNgYBAUZEAlAATcAIn9bJAvAAAAAElFTkSuQmCC"
            ))
        try (indexed ? palettePNG : Self.pngData()).write(to: assets.appendingPathComponent(src))
        let renderer = try Renderer()
        var image = Node(id: "next", type: "image", props: ["src": .value(.string(src))])
        image.start = 2
        let scene = ArclightCore.Scene(id: "cut", nodes: [image])
        renderer.prepareUpcomingImages(scene: scene, assets: assets, time: 1.25)
        let path = assets.appendingPathComponent(src).path
        let key = path + "#srgb#" + String(FileStamp.of(path))
        for _ in 0..<200 {
            if let texture = renderer.upcomingImages.take(key) {
                #expect(texture.width == 8 && texture.height == 4)
                #expect(renderer.images.isEmpty)
                let synchronous = try #require(renderer.texture(src: src, assets: assets))
                #expect(synchronous.width == texture.width && synchronous.height == texture.height)
                return
            }
            try await Task.sleep(for: .milliseconds(10))
        }
        Issue.record("The upcoming image was not prepared.")
    }

    static let svg =
        ##"<svg xmlns="http://www.w3.org/2000/svg" width="100" height="50" viewBox="0 0 100 50"><rect width="100" height="50" fill="#f00"/></svg>"##

    static func run(_ server: MCPServer, _ name: String, _ a: [String: JSONValue]) throws -> String {
        guard let tool = server.tools.first(where: { $0.name == name }) else { throw ToolError("no tool \(name)") }
        return try tool.run(a).compactMap { $0.object?["text"]?.string }.joined(separator: "\n")
    }

    static func pngData() throws -> Data {
        let rep = try #require(
            NSBitmapImageRep(
                bitmapDataPlanes: nil, pixelsWide: 8, pixelsHigh: 4, bitsPerSample: 8, samplesPerPixel: 4,
                hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
        return try #require(rep.representation(using: .png, properties: [:]))
    }

    static func externalFile(_ ext: String, contents: Data) throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + "." + ext)
        try contents.write(to: url)
        return url
    }

    @Test func repeatedWritesReturnUniqueNamesAndPreserveReferencedBytes() throws {
        let image = Node(id: "icon", type: "image", props: ["src": .value("icon.png")])
        let box = try TempProject(scenes: [Scene(id: "s", duration: 3, nodes: [image])])
        defer { box.remove() }
        let server = MCPServer(projectPath: box.url.path)
        let first = try Self.run(server, "asset_write", ["name": "icon.png", "svg": .string(Self.svg), "width": 16])
        #expect(first.contains("src: icon.png"))
        let original = box.store.assetsURL.appendingPathComponent("icon.png")
        let before = try Data(contentsOf: original)
        let blue = Self.svg.replacingOccurrences(of: "#f00", with: "#00f")
        let second = try Self.run(server, "asset_write", ["name": "icon.svg", "svg": .string(blue), "width": 16])
        #expect(second.contains("src: icon-2.png"))
        let png = try Self.pngData()
        let third = try Self.run(
            server, "asset_write", ["name": "icon.png", "base64": .string(png.base64EncodedString())])
        #expect(third.contains("src: icon-3.png"))
        #expect(try Data(contentsOf: original) == before)
        #expect(try Data(contentsOf: box.store.assetsURL.appendingPathComponent("icon-2.png")) != before)
        #expect(try Data(contentsOf: box.store.assetsURL.appendingPathComponent("icon-3.png")) == png)
    }

    @Test func concurrentImageWritesRetainEveryAsset() async throws {
        let box = try TempProject()
        defer { box.remove() }
        let url = box.url, png = try Self.pngData()
        let names = try await withThrowingTaskGroup(of: String.self) { group in
            for _ in 0..<8 {
                group.addTask {
                    try AssetWriter.writeImage(png, name: "badge.png", to: ProjectStore(url: url)).src
                }
            }
            var results = Set<String>()
            for try await name in group { results.insert(name) }
            return results
        }
        #expect(names.count == 8)
        #expect(try Set(FileManager.default.contentsOfDirectory(atPath: box.store.assetsURL.path)) == names)
    }

    @Test func externalImagePathNeedsReadApproval() throws {
        let tp = try TempProject("aw-path")
        defer { tp.remove() }
        let ext = try Self.externalFile("png", contents: Self.pngData())
        defer { try? FileManager.default.removeItem(at: ext) }
        let server = MCPServer(projectPath: tp.url.path)
        let args: [String: JSONValue] = ["name": "ext.png", "path": .string(ext.path)]
        #expect(throws: ToolError.self) { try Self.run(server, "asset_write", args) }
        server.authorization.approve = { $0.capability == .read }
        let out = try Self.run(server, "asset_write", args)
        #expect(out.contains("src: ext.png"))
        #expect(FileManager.default.fileExists(atPath: tp.store.assetsURL.appendingPathComponent("ext.png").path))
    }

    @Test func externalSVGPathRasterizesToPNG() throws {
        let tp = try TempProject("aw-svgpath")
        defer { tp.remove() }
        let ext = try Self.externalFile("svg", contents: Data(Self.svg.utf8))
        defer { try? FileManager.default.removeItem(at: ext) }
        let server = MCPServer(projectPath: tp.url.path)
        server.authorization.approve = { $0.capability == .read }
        let out = try Self.run(server, "asset_write", ["name": "vec", "path": .string(ext.path), "width": 200])
        #expect(out.contains("src: vec.png"))
        let data = try Data(contentsOf: tp.store.assetsURL.appendingPathComponent("vec.png"))
        #expect(NSBitmapImageRep(data: data)?.pixelsWide == 200)
    }

    @Test func projectAssetNamePathNeedsNoApproval() throws {
        let tp = try TempProject("aw-inner")
        defer { tp.remove() }
        try FileManager.default.createDirectory(at: tp.store.assetsURL, withIntermediateDirectories: true)
        try Self.pngData().write(to: tp.store.assetsURL.appendingPathComponent("src.png"))
        let server = MCPServer(projectPath: tp.url.path)
        server.authorization.approve = { _ in false }
        let out = try Self.run(server, "asset_write", ["name": "copy.png", "path": "src.png"])
        #expect(out.contains("src: copy.png"))
    }

    @Test func conflictingInputsAreRejected() throws {
        let tp = try TempProject("aw-conflict")
        defer { tp.remove() }
        let server = MCPServer(projectPath: tp.url.path)
        let b64 = try Self.pngData().base64EncodedString()
        let cases: [[String: JSONValue]] = [
            ["name": "x", "path": "a.png", "svg": .string(Self.svg)],
            ["name": "x", "path": "a.png", "base64": .string(b64)],
            ["name": "x", "svg": .string(Self.svg), "base64": .string(b64)],
        ]
        for a in cases {
            #expect(throws: ToolError.self) { try Self.run(server, "asset_write", a) }
        }
        #expect(throws: ToolError.self) { try Self.run(server, "asset_write", ["name": "x"]) }
    }

    @Test func oversizedInlinePayloadsPointToPath() throws {
        let tp = try TempProject("aw-big")
        defer { tp.remove() }
        let server = MCPServer(projectPath: tp.url.path)
        let big = String(repeating: "A", count: AssetSource.maxInlineBytes + 1)
        for key in ["svg", "base64"] {
            do {
                _ = try Self.run(server, "asset_write", ["name": "x", key: .string(big)])
                Issue.record("\(key) payload was accepted")
            } catch {
                #expect("\(error)".contains("path"), "\(error)")
            }
        }
    }

    @Test func inlineSvgAndBase64StillWork() throws {
        let tp = try TempProject("aw-inline")
        defer { tp.remove() }
        let server = MCPServer(projectPath: tp.url.path)
        let out = try Self.run(server, "asset_write", ["name": "badge", "svg": .string(Self.svg), "width": 400])
        #expect(out.contains("src: badge.png"))
        let out2 = try Self.run(
            server, "asset_write", ["name": "photo.png", "base64": .string(Self.pngData().base64EncodedString())])
        #expect(out2.contains("src: photo.png"))
    }

    @Test func symbolSvgPathExtractsAndJoinsPathData() throws {
        let tp = try TempProject("sym-svgpath")
        defer { tp.remove() }
        let svg =
            ##"<svg xmlns="http://www.w3.org/2000/svg" viewBox="-50 -50 100 100"><path d="M0 -10 L10 0 L-10 0 Z"/><path d="M0 0 L5 5"/></svg>"##
        let ext = try Self.externalFile("svg", contents: Data(svg.utf8))
        defer { try? FileManager.default.removeItem(at: ext) }
        let server = MCPServer(projectPath: tp.url.path)
        server.authorization.approve = { $0.capability == .read }
        let out = try Self.run(server, "symbol_save", ["pack": "brand", "id": "mark", "svg_path": .string(ext.path)])
        #expect(out.contains("symbol: brand/mark"))
        let file = tp.url.appendingPathComponent(ProjectLayout.symbols).appendingPathComponent("brand.json")
        let j = try #require(JSONFile.read(JSONValue.self, from: file))
        #expect(j["symbols"]?.array?.first?["path"]?.string == "M0 -10 L10 0 L-10 0 Z M0 0 L5 5")
    }

    @Test func symbolSvgPathAcceptsRawDataFileAndDeniesWithoutApproval() throws {
        let tp = try TempProject("sym-raw")
        defer { tp.remove() }
        let ext = try Self.externalFile("txt", contents: Data("M0 0 L10 10 Z".utf8))
        defer { try? FileManager.default.removeItem(at: ext) }
        let server = MCPServer(projectPath: tp.url.path)
        let args: [String: JSONValue] = ["pack": "brand", "id": "raw", "svg_path": .string(ext.path)]
        #expect(throws: ToolError.self) { try Self.run(server, "symbol_save", args) }
        #expect(!Symbols.exists("brand/raw", project: tp.url))
        server.authorization.approve = { $0.capability == .read }
        #expect(try Self.run(server, "symbol_save", args).contains("symbol: brand/raw"))
        #expect(Symbols.exists("brand/raw", project: tp.url))
    }

    @Test func symbolPathInputsAreExclusive() throws {
        let tp = try TempProject("sym-conflict")
        defer { tp.remove() }
        let server = MCPServer(projectPath: tp.url.path)
        #expect(throws: ToolError.self) {
            try Self.run(server, "symbol_save", ["pack": "p", "id": "i", "path": "M0 0 L1 1 Z", "svg_path": "a.svg"])
        }
        #expect(throws: ToolError.self) { try Self.run(server, "symbol_save", ["pack": "p", "id": "i"]) }
        let out = try Self.run(server, "symbol_save", ["pack": "p", "id": "i", "path": "M0 0 L1 1 Z"])
        #expect(out.contains("symbol: p/i"))
    }

    @Test func assetSourceGuards() throws {
        let tp = try TempProject("src-guards")
        defer { tp.remove() }
        #expect(throws: AssetWriter.Failure.self) {
            try AssetSource.read(tp.url.appendingPathComponent("missing.png"))
        }
        #expect(throws: AssetWriter.Failure.self) { try AssetSource.read(tp.url) }
        #expect(throws: AssetWriter.Failure.self) {
            try AssetSource.pathData(fromSVG: "<svg xmlns=\"http://www.w3.org/2000/svg\"><rect width=\"1\"/></svg>")
        }
        #expect(throws: AssetWriter.Failure.self) { try AssetSource.symbolPath(fromFile: Data()) }
        let png = try Self.pngData()
        #expect(AssetSource.isSVG(Data(Self.svg.utf8)) && !AssetSource.isSVG(png))
    }
}
