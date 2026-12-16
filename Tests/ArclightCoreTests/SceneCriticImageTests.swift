import CoreGraphics
import Foundation
import Testing

@testable import ArclightCore

@Suite struct SceneCriticImageTests {
    private let project = Project(name: "Img", size: [1920, 1080], fps: 30)

    private func tempDir() throws -> URL {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("arclight-critic-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    private func writeImage(_ name: String, width: Int, height: Int, in dir: URL) throws {
        let ctx = try #require(ImageData.context(width, height))
        ctx.setFillColor(CGColor(red: 0.8, green: 0.2, blue: 0.2, alpha: 1))
        ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
        let data = try #require(ctx.makeImage().flatMap(ImageData.png))
        try data.write(to: dir.appendingPathComponent(name))
    }

    private func imageNode(
        _ id: String, src: String, width: Double? = nil, height: Double? = nil, parent: String? = nil,
        extra: [String: Prop] = [:]
    ) -> Node {
        var props: [String: Prop] = ["src": .value(.string(src)), "x": .value(960), "y": .value(540)]
        if let width { props["width"] = .value(.number(width)) }
        if let height { props["height"] = .value(.number(height)) }
        for (k, v) in extra { props[k] = v }
        return Node(id: id, type: "image", parent: parent, props: props)
    }

    private func scene(_ nodes: [Node], duration: Double = 3) -> Scene {
        var s = Scene(id: "img", duration: duration)
        s.background = .value("#101014")
        s.nodes = nodes
        return s
    }

    private func quality(_ issues: [SceneIssue], node: String) -> [SceneIssue] {
        issues.filter {
            $0.node == node && ($0.message.contains("upscaled") || $0.message.contains("aspect distorted"))
        }
    }

    @Test func cropShrinksSampledSourceAndTriggersUpscale() throws {
        let dir = try tempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        try writeImage("big.png", width: 1000, height: 1000, in: dir)

        let plain = scene([imageNode("pic", src: "big.png", width: 800, height: 800)])
        #expect(quality(SceneCritic.analyze(plain, project: project, assets: dir), node: "pic").isEmpty)

        let cropped = scene([
            imageNode(
                "pic", src: "big.png", width: 800, height: 800, extra: ["crop": .value([0.25, 0.25, 0.5, 0.5])])
        ])
        let issues = quality(SceneCritic.analyze(cropped, project: project, assets: dir), node: "pic")
        let issue = try #require(issues.first)
        #expect(issues.count == 1)
        #expect(issue.severity == .warning && issue.category == .layout)
        #expect(issue.message.contains("upscaled 1.60x"))
        #expect(issue.message.contains("500x500px of source"))
        #expect(!issue.message.contains("aspect distorted"))
    }

    @Test func cropWithCoverKeepsAspectAndScale() throws {
        let dir = try tempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        try writeImage("wide.png", width: 1600, height: 900, in: dir)
        let s = scene([
            imageNode(
                "pic", src: "wide.png", width: 800, height: 800,
                extra: ["crop": .value([0, 0, 0.5, 1]), "fit": .value("cover")])
        ])
        #expect(quality(SceneCritic.analyze(s, project: project, assets: dir), node: "pic").isEmpty)
    }

    @Test func parentZoomUpscalesOnceAtFirstViolatingSample() throws {
        let dir = try tempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        try writeImage("plate.png", width: 800, height: 600, in: dir)

        var zoom = Node(id: "g", type: "group")
        zoom.start = 0; zoom.end = 4
        zoom.props["scale"] = .keys([Keyframe(t: 0, v: 1), Keyframe(t: 4, v: 2.5)])
        var pic = imageNode("pic", src: "plate.png", width: 800, height: 600, parent: "g")
        pic.start = 0; pic.end = 4
        let issues = quality(
            SceneCritic.analyze(scene([zoom, pic], duration: 4), project: project, assets: dir), node: "pic")
        let issue = try #require(issues.first)
        #expect(issues.count == 1)
        #expect(issue.message.contains("upscaled"))
        #expect(!issue.message.contains("aspect distorted"))
        #expect(abs((issue.time ?? 0) - 1.8) < 0.01)

        var still = Node(id: "g", type: "group")
        still.props["scale"] = .value(1)
        let flat = imageNode("pic", src: "plate.png", width: 800, height: 600, parent: "g")
        #expect(
            quality(SceneCritic.analyze(scene([still, flat], duration: 4), project: project, assets: dir), node: "pic")
                .isEmpty)
    }

    @Test func normalAndFittedAspectsStaySilent() throws {
        let dir = try tempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        try writeImage("photo.png", width: 800, height: 600, in: dir)

        let cases: [Node] = [
            imageNode("match", src: "photo.png", width: 800, height: 600),
            imageNode("contain", src: "photo.png", width: 1000, height: 1000, extra: ["fit": .value("contain")]),
            imageNode("cover", src: "photo.png", width: 800, height: 800, extra: ["fit": .value("cover")]),
            imageNode("widthOnly", src: "photo.png", width: 1000),
            imageNode("boundary", src: "photo.png", width: 1200, height: 900),
        ]
        for n in cases {
            let issues = quality(SceneCritic.analyze(scene([n]), project: project, assets: dir), node: n.id)
            #expect(issues.isEmpty, "\(n.id): \(issues.map(\.line))")
        }
    }

    @Test func intentionalStretchWarnsAspectWithoutUpscale() throws {
        let dir = try tempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        try writeImage("photo.png", width: 800, height: 600, in: dir)
        let s = scene([imageNode("pic", src: "photo.png", width: 1200, height: 600)])
        let issues = quality(SceneCritic.analyze(s, project: project, assets: dir), node: "pic")
        let issue = try #require(issues.first)
        #expect(issues.count == 1)
        #expect(issue.message.contains("aspect distorted 1.50x"))
        #expect(!issue.message.contains("upscaled"))
    }

    @Test func nonUniformParentScaleDistortsAspect() throws {
        let dir = try tempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        try writeImage("photo.png", width: 800, height: 600, in: dir)
        var g = Node(id: "g", type: "group")
        g.props["scale"] = .value([1.3, 1])
        let pic = imageNode("pic", src: "photo.png", width: 800, height: 600, parent: "g")
        let issues = quality(SceneCritic.analyze(scene([g, pic]), project: project, assets: dir), node: "pic")
        let issue = try #require(issues.first)
        #expect(issues.count == 1)
        #expect(issue.message.contains("aspect distorted 1.30x"))
        #expect(!issue.message.contains("upscaled"))
    }

    @Test func missingAndVectorSourcesAreIgnored() throws {
        let dir = try tempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        try Data("<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"10\" height=\"10\"></svg>".utf8)
            .write(to: dir.appendingPathComponent("logo.svg"))
        try writeImage("ok.png", width: 100, height: 100, in: dir)
        let s = scene([
            imageNode("vector", src: "logo.svg", width: 4000, height: 3000),
            imageNode("missing", src: "absent.png", width: 4000, height: 3000),
            imageNode("raster", src: "ok.png", width: 400, height: 400),
        ])
        let issues = SceneCritic.analyze(s, project: project, assets: dir)
        #expect(quality(issues, node: "vector").isEmpty)
        #expect(quality(issues, node: "missing").isEmpty)
        #expect(quality(issues, node: "raster").count == 1)
    }

    @Test func sharedFileWarnsOncePerNode() throws {
        let dir = try tempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        try writeImage("small.png", width: 400, height: 300, in: dir)
        let s = scene([
            imageNode("a", src: "small.png", width: 800, height: 600),
            imageNode("b", src: "small.png", width: 800, height: 600),
        ])
        let issues = SceneCritic.analyze(s, project: project, assets: dir)
        #expect(quality(issues, node: "a").count == 1)
        #expect(quality(issues, node: "b").count == 1)
    }

    @Test func relativeSourceWithoutAssetsIsSkipped() throws {
        let s = scene([imageNode("pic", src: "critic-absent-\(UUID().uuidString).png", width: 4000, height: 3000)])
        #expect(quality(SceneCritic.analyze(s, project: project), node: "pic").isEmpty)
    }
}
