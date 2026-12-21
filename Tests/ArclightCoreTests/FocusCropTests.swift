import CoreGraphics
import Foundation
import Testing

@testable import ArclightCore
@testable import ArclightMCP

private func focusArtwork(_ p: TempProject) throws -> String {
    let ctx = try #require(ImageData.context(400, 200))
    ctx.setFillColor(CGColor(gray: 1, alpha: 1))
    ctx.fill(CGRect(x: 0, y: 0, width: 400, height: 200))
    let image = try #require(ctx.makeImage())
    return try p.store.createAsset(#require(ImageData.png(image)), name: "badge.png")
}

@Suite struct FocusCropTests {
    @Test func cardDetailUsesOnlyVisibleTextAtTheRequestedTime() throws {
        let p = try TempProject("visible-type")
        defer { p.remove() }
        var scene = Scene(id: "preview", duration: 2)
        let label = Node(
            id: "label", type: "text",
            props: ["x": .value(240), "y": .value(120), "text": .value("18:30"), "size": .value(42)])
        var hidden = label
        hidden.id = "hidden"
        hidden.props["opacity"] = .value(0)
        var offscreen = label
        offscreen.id = "outside"
        offscreen.props["x"] = .value(-800)
        scene.nodes = [label, hidden, offscreen]
        let project = p.store.project
        let rect = try #require(ContactSheet.nodeBounds(scene, project: project, node: label.id, time: 0.5))
        #expect(ContactSheet.textBounds(scene, project: project, time: 0.5) == [rect])
        scene.nodes[0].props["reveal"] = .value(["delay": 1, "duration": 0.3, "stagger": 0.04])
        #expect(ContactSheet.textBounds(scene, project: project, time: 0.5).isEmpty)
        #expect(ContactSheet.textBounds(scene, project: project, time: 1.31).isEmpty)
        #expect(ContactSheet.textBounds(scene, project: project, time: 1.8) == [rect])
    }

    @Test func imageUsesNaturalSizeAspectCropAndFit() throws {
        let p = try TempProject("focus-image")
        defer { p.remove() }
        let src = try focusArtwork(p)
        func bounds(_ props: [String: Prop]) -> CGRect? {
            var n = Node(id: "img", type: "image", props: props)
            n.props["src"] = .value(.string(src))
            n.props["x"] = .value(960)
            n.props["y"] = .value(540)
            return ContactSheet.nodeBounds(
                Scene(id: "s", nodes: [n]), project: p.store.project, assets: p.store.assetsURL, node: n.id, time: 0)
        }
        #expect(bounds([:])?.size == CGSize(width: 400, height: 200))
        #expect(bounds(["width": .value(540)])?.size == CGSize(width: 540, height: 270))
        #expect(bounds(["height": .value(160)])?.size == CGSize(width: 320, height: 160))
        #expect(
            bounds(["width": .value(400), "crop": .value([0, 0, 0.5, 1])])?.size == CGSize(width: 400, height: 400))
        let contained = bounds(["width": .value(700), "height": .value(700), "fit": .value("contain")])
        #expect(contained?.size == CGSize(width: 700, height: 350))
    }

    @Test func groupUsesVisibleDescendantsAndProjectVariantAtSceneFPS() throws {
        let p = try TempProject("focus-group")
        defer { p.remove() }
        var project = p.store.project
        var variant = LanguageVariant()
        variant.images["original.png"] = try focusArtwork(p)
        project.languages["fr"] = variant
        project.language = "fr"
        var scene = Scene(id: "g")
        scene.fps = 12
        scene.nodes = [
            Node(id: "group", type: "group", props: ["x": .value(500), "y": .value(400)]),
            Node(id: "nested", type: "group", parent: "group", props: ["rotation": .value(90)]),
            Node(
                id: "badge", type: "image", parent: "nested",
                props: [
                    "src": .value("original.png"), "width": .value(200), "step": .value(5),
                    "x": .keys([Keyframe(t: 0, v: 0), Keyframe(t: 1, v: 120)]),
                ]),
            Node(id: "box", type: "shape", parent: "group", props: ["x": .value(150)]),
            Node(id: "hidden", type: "shape", parent: "group", props: ["x": .value(900), "opacity": .value(0)]),
            Node(id: "off", type: "shape", parent: "group", props: ["x": .value(3000)]),
            Node(id: "other", type: "shape", props: ["x": .value(800)]),
        ]
        func bounds(_ id: String) -> CGRect? {
            ContactSheet.nodeBounds(scene, project: project, assets: p.store.assetsURL, node: id, time: 0.5)
        }
        // Stepped time is 5/12, so the rotated badge is centered 50 pixels below the group's origin.
        let badge = try #require(bounds("badge"))
        #expect(abs(badge.midY - 450) < 0.01 && abs(badge.width - 100) < 0.01)
        let group = try #require(bounds("group"))
        #expect(abs(group.minX - 450) < 0.01 && abs(group.maxX - 700) < 0.01)
        #expect(abs(group.minY - 350) < 0.01 && abs(group.maxY - 550) < 0.01)
        #expect(bounds("hidden") == nil)
        #expect(bounds("off") == nil)
    }

    @Test func ignoresMasksInvisibleParentsAndMalformedChains() {
        let s = Scene(
            id: "g",
            nodes: [
                Node(id: "root", type: "group"),
                Node(
                    id: "mask", type: "shape", parent: "root",
                    props: [
                        "x": .value(100), "y": .value(100), "width": .value(200), "height": .value(200),
                    ]),
                Node(
                    id: "box", type: "shape", parent: "root",
                    props: [
                        "x": .value(100), "y": .value(100), "mask": .value(["node": "mask"]),
                    ]),
                Node(id: "box", type: "shape", parent: "root", props: ["x": .value(500)]),
                Node(id: "hidden", type: "group", parent: "root", props: ["visible": .value(false)]),
                Node(id: "child", type: "shape", parent: "hidden", props: ["x": .value(700)]),
                Node(id: "a", type: "group", parent: "b"),
                Node(id: "b", type: "group", parent: "a"),
            ])
        func bounds(_ id: String) -> CGRect? {
            ContactSheet.nodeBounds(s, project: Project(name: "test"), node: id, time: 0)
        }
        #expect(bounds("root") == CGRect(x: 50, y: 50, width: 100, height: 100))
        #expect(bounds("mask") == nil && bounds("child") == nil && bounds("a") == nil)
    }

    @Test func focusUsesTheRevealedEdgeOfALayerOrGroup() {
        var edge = Node(
            id: "edge", type: "shape",
            props: [
                "x": .value(1820), "y": .value(540), "width": .value(80), "height": .value(100),
            ])
        var group = Node(id: "group", type: "group")
        var band = Node(
            id: "band", type: "shape", parent: "group",
            props: [
                "x": .value(960), "y": .value(540), "width": .value(1920), "height": .value(500),
                "mask": .value(["node": "edge"]),
            ])
        func bounds(_ id: String) -> CGRect? {
            let s = Scene(id: "s", nodes: [edge, group, band])
            return ContactSheet.nodeBounds(s, project: Project(name: "test"), node: id, time: 0)
        }
        let reveal = CGRect(x: 1780, y: 490, width: 80, height: 100)
        let full = CGRect(x: 0, y: 290, width: 1920, height: 500)
        #expect(bounds("band") == reveal && bounds("group") == reveal)
        band.props["mask"] = .value(["node": "edge", "invert": true])
        #expect(bounds("band") == full && bounds("group") == full)
        band.props["mask"] = nil
        group.props["mask"] = .value(["node": "edge", "mode": "luma"])
        #expect(bounds("band") == reveal && bounds("group") == reveal)
        edge.props["y"] = .value(90)
        #expect(bounds("band") == nil && bounds("group") == nil)
        group.props["mask"] = .value(["node": "edge", "invert": true])
        #expect(bounds("group") == full)
        // An isolated group's child cannot resolve a mask from the outer stack.
        group.props["mask"] = nil
        group.props["blend"] = .value("screen")
        band.props["mask"] = .value(["node": "edge"])
        #expect(bounds("band") == full)
    }

    @Test func maskReferencesAreNotFollowedRecursively() {
        let s = Scene(
            id: "loop",
            nodes: [
                Node(id: "a", type: "shape", props: ["mask": .value(["node": "b"])]),
                Node(id: "b", type: "shape", props: ["mask": .value(["node": "a"])]),
                Node(id: "c", type: "shape", props: ["mask": .value(["node": "a"])]),
            ])
        let project = Project(name: "test")
        #expect(ContactSheet.nodeBounds(s, project: project, node: "a", time: 0) == nil)
        #expect(
            ContactSheet.nodeBounds(s, project: project, node: "c", time: 0)
                == CGRect(x: 0, y: 0, width: 50, height: 50))
    }

    @Test func metadataLookupStaysInAssets() throws {
        let p = try TempProject("focus-path")
        defer { p.remove() }
        let assets = p.store.assetsURL
        let src = try focusArtwork(p)
        let outside = p.url.appendingPathComponent("outside.png")
        try FileManager.default.copyItem(at: assets.appendingPathComponent(src), to: outside)
        try FileManager.default.createSymbolicLink(
            at: assets.appendingPathComponent("link.png"), withDestinationURL: outside)
        for path in ["../outside.png", outside.path, "link.png", "missing.png"] {
            let n = Node(
                id: "img", type: "image",
                props: [
                    "src": .value(.string(path)), "width": .value(100), "x": .value(100), "y": .value(100),
                ])
            var scene = Scene(id: "s", nodes: [n])
            #expect(
                ContactSheet.nodeBounds(scene, project: p.store.project, assets: assets, node: n.id, time: 0) == nil)
            scene.nodes[0].props["height"] = .value(100)
            scene.nodes[0].props["fit"] = .value("contain")
            let box = ContactSheet.nodeBounds(scene, project: p.store.project, assets: assets, node: n.id, time: 0)
            #expect(box == CGRect(x: 50, y: 50, width: 100, height: 100))
        }
    }

    @Test func bmpMetadataProvidesMissingDimension() throws {
        let p = try TempProject("focus-bmp")
        defer { p.remove() }
        // A 2×1, 24-bit bitmap.
        let data = try #require(
            Data(base64Encoded: "Qk0+AAAAAAAAADYAAAAoAAAAAgAAAAEAAAABABgAAAAAAAgAAAAAAAAAAAAAAAAAAAAAAAAA/wAAAP8AAAA="))
        let src = try p.store.createAsset(data, name: "art.bmp")
        let n = Node(
            id: "image", type: "image",
            props: [
                "src": .value(.string(src)), "width": .value(100), "x": .value(100), "y": .value(100),
            ])
        let box = ContactSheet.nodeBounds(
            Scene(id: "s", nodes: [n]), project: p.store.project, assets: p.store.assetsURL, node: n.id, time: 0)
        #expect(box?.size == CGSize(width: 100, height: 50))
    }

    @Test(.requiresMetal) func focusReturnsEntireProjectSymbolAndCentersOversizedObjects() throws {
        let scene = Scene(
            id: "poster",
            nodes: [
                Node(
                    id: "wide", type: "symbol",
                    props: [
                        "symbol": .value("trial/ribbon"), "size": .value(120), "x": .value(500), "y": .value(205),
                    ]),
                Node(
                    id: "banner", type: "shape",
                    props: [
                        "width": .value(1700), "height": .value(500), "x": .value(960), "y": .value(540),
                    ]),
                Node(
                    id: "edge", type: "shape",
                    props: [
                        "width": .value(80), "height": .value(100), "x": .value(1820), "y": .value(950),
                    ]),
                Node(
                    id: "reveal", type: "shape",
                    props: [
                        "width": .value(1920), "height": .value(120), "x": .value(960), "y": .value(950),
                        "mask": .value(["node": "edge"]),
                    ]),
            ])
        let p = try TempProject("focus-symbol", scenes: [scene])
        defer { p.remove() }
        try AssetWriter.saveSymbol(
            pack: "trial", id: "ribbon", name: nil, path: "M0 0H620L720 60L620 120H0L100 60Z", rim: nil,
            evenOdd: false, scope: .project, project: p.url)
        let server = MCPServer(projectPath: p.url.path)
        let tool = try #require(server.tools.first { $0.name == "render_frames" })
        func crop(_ id: String) throws -> (CGImage, String) {
            let out = try tool.run(["scene": "poster", "time": 0.5, "focus": .string(id)])
            let b64 = try #require(out.first?["data"]?.string)
            let data = try #require(Data(base64Encoded: b64))
            return (try ImageData.decode(data), try #require(out.last?["text"]?.string))
        }
        let (ribbon, _) = try crop("wide")
        #expect(ribbon.width == 864 && ribbon.height == 264)
        let (banner, note) = try crop("banner")
        #expect(banner.width == ContactSheet.maxInspectionEdge && banner.height == 840)
        #expect(note.contains("[320,120,1280,840]") && note.contains("center only"))
        let (reveal, detail) = try crop("reveal")
        #expect(reveal.width == 100 && reveal.height == 120)
        #expect(detail.contains("[1770,890,100,120]") && !detail.contains("center only"))
    }
}
