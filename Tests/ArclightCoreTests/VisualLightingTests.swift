import CoreGraphics
import Foundation
import Testing

@testable import ArclightCore
@testable import ArclightMCP

@Suite struct VisualLightingTests {
    private let project = Project(name: "Lighting", size: [200, 200])
    private let bloom: JSONValue = [
        "tonemap": true, "gradeOverlay": true, "bloom": ["intensity": 0.4, "threshold": 1],
    ]

    private func node(_ id: String, _ type: String, _ props: [String: JSONValue]) -> Node {
        var values: [String: JSONValue] = ["x": 100, "y": 100]
        values.merge(props) { _, v in v }
        return Node(id: id, type: type, props: values.mapValues { .value($0) })
    }

    private func scene(_ nodes: [Node], post: JSONValue = [:], fog: JSONValue? = nil, camera: JSONValue? = nil) -> Scene
    {
        var s = Scene(id: "test", duration: 2, nodes: nodes)
        s.background = .value("#000000")
        s.post = .value(post)
        s.fog = fog.map(Prop.value)
        s.camera = camera.map(Prop.value)
        return s
    }

    private func render(_ renderer: Renderer, _ s: Scene, assets: URL? = nil) throws -> CGImage {
        try renderer.image(scene: s, project: project, assets: assets, time: 1)
    }

    private func pixel(_ image: CGImage, _ x: Int = 100, _ y: Int = 100) -> (r: Int, g: Int, b: Int) {
        let data = image.dataProvider!.data!
        let bytes = CFDataGetBytePtr(data)!
        let i = image.bytesPerRow * y + 4 * x
        return (Int(bytes[i + 2]), Int(bytes[i + 1]), Int(bytes[i]))
    }

    @Test func schemaGuideAndRanges() throws {
        let guide = try #require(MCPServer.promptPreview("lighting"))
        #expect(Guide.topicNames.contains("lighting"))
        for word in ["emissive", "gradeOverlay", "tonemap", "halation", "multiply", "image_depth"] {
            #expect(guide.contains(word))
        }
        for type in ["shape", "text", "box", "model"] {
            #expect(Schema.check(node("source", type, ["emissive": 8])).isEmpty)
            #expect(!Schema.check(node("source", type, ["emissive": 8.1])).isEmpty)
        }
        #expect(Schema.check(node("panel", "box", ["front": ["emissive": 3]])).isEmpty)
        #expect(!Schema.check(node("panel", "box", ["front": ["emissive": -1]])).isEmpty)
        let s = scene(
            [],
            post: [
                "temperature": -1, "shadowTint": "#34567880", "highlightTint": "#ffa244",
                "bloom": ["intensity": 0.5, "halation": 1],
            ], fog: ["density": 0.002, "heightFalloff": 0.01, "horizonY": -120])
        #expect(Schema.checkScene(s).isEmpty)
        let invalid = scene(
            [], post: ["temperature": 2, "bloom": ["halation": -1]], fog: ["density": -1, "heightFalloff": -2])
        #expect(Schema.checkScene(invalid).count == 4)
    }

    @Test(.requiresMetal) func emissiveSourcesBloomEvenInShade() throws {
        let r = try Renderer()
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        try TestGLB.cube().write(to: dir.appendingPathComponent("cube.glb"))
        let sources = [
            node("flat", "shape", ["width": 36, "height": 36, "fill": "#ff6500", "emissive": 4]),
            node(
                "gradient", "shape",
                [
                    "3d": true, "width": 36, "height": 36, "emissive": 4,
                    "fill": ["radial": [0, 0, 25], "stops": [[0, "#ff6200"], [1, "#ff0000"]]],
                ]),
            node(
                "box", "box",
                ["size": [36, 36, 8], "color": "#ff0000", "light": [0, 0, 1], "shade": 1, "emissive": 4]),
            node(
                "face", "box",
                ["size": [36, 36, 8], "light": [0, 0, 1], "shade": 1, "front": ["color": "#ff0000", "emissive": 4]]),
            node("mesh", "model", ["size": 36, "src": "cube.glb", "shade": 1, "light": [0, 0, 1], "emissive": 4]),
        ]
        for source in sources {
            let frame = try render(r, scene([source], post: bloom), assets: dir)
            #expect(pixel(frame).r > 220, "\(source.id)")
            #expect(pixel(frame, 125).r > 30, "\(source.id)")
        }
        var dark = sources[2]
        dark.props["front"] = .value(["emissive": 0])
        #expect(try pixel(render(r, scene([dark], post: bloom))).r == 0)
    }

    @Test(.requiresMetal) func plainTypeStaysOutOfHDRBloom() throws {
        let r = try Renderer()
        let source = node("lamp", "shape", ["x": 16, "width": 12, "height": 12, "fill": "#ff0000", "emissive": 4])
        for tracking in [0.0, -12.0] {
            let label = node(
                "label", "text",
                [
                    "text": "HH", "font": "Helvetica-Bold", "size": 56,
                    "tracking": .number(tracking), "align": "center", "valign": "middle", "color": "#ffffff",
                ])
            func greenTotal(_ n: Node, post: JSONValue) throws -> Int {
                let frame = try render(r, scene([source, n], post: post))
                var sum = 0
                for y in stride(from: 40, to: 160, by: 2) {
                    for x in stride(from: 42, to: 158, by: 2) { sum += pixel(frame, x, y).g }
                }
                return sum
            }
            let unlit = try greenTotal(label, post: ["tonemap": true, "gradeOverlay": true])
            #expect(unlit > 0)
            #expect(try greenTotal(label, post: bloom) == unlit)
            var lit = label
            lit.props["emissive"] = .value(4)
            #expect(try greenTotal(lit, post: bloom) > unlit * 2)
        }
    }

    @Test(.requiresMetal) func switchingOffALampDoesNotChangeTheBloomKnee() throws {
        let r = try Renderer()
        let white = node("paper", "shape", ["width": 32, "height": 32, "fill": "#ffffff"])
        var source = node("lamp", "shape", ["x": 10, "fill": "#ff0000", "width": 8, "height": 8])
        source.props["emissive"] = .keys([Keyframe(t: 0, v: 4), Keyframe(t: 1, v: 0)])
        let off = try render(r, scene([white, source], post: bloom))
        #expect(pixel(off, 120).g == 0)
        source.end = 0.5
        let gone = try render(r, scene([white, source], post: bloom))
        #expect(pixel(gone, 120).g == 0)
        source.props["emissive"] = .value(0)
        let legacy = try render(r, scene([white], post: bloom))
        let neutral = try render(r, scene([white, source], post: bloom))
        #expect(pixel(legacy, 120).g > 0)
        #expect(pixel(neutral, 120) == pixel(legacy, 120))
    }

    @Test(.requiresMetal) func gradeSeparatesShadowsHighlightsAndOverlay() throws {
        let r = try Renderer()
        let swatches = [
            node("dark", "shape", ["x": 50, "fill": "#404040"]),
            node("bright", "shape", ["x": 150, "fill": "#dddddd"]),
        ]
        let frame = try render(
            r, scene(swatches, post: ["gradeOverlay": true, "shadowTint": "#3078ff", "highlightTint": "#ff8200"]))
        let dark = pixel(frame, 50), bright = pixel(frame, 150)
        #expect(dark.b > dark.r + 5)
        #expect(bright.r > bright.b + 10)
        for temp in [-1.0, 1.0] {
            let post: JSONValue = ["temperature": .number(temp), "gradeOverlay": true]
            let p = pixel(try render(r, scene(swatches, post: post)), 50)
            #expect(Double(p.r - p.b) * temp > 8)
        }
        let bypass = pixel(try render(r, scene(swatches, post: ["temperature": 1])), 50)
        #expect(bypass.r == bypass.b)
        let neutral = try render(
            r, scene(swatches, post: ["temperature": 0, "shadowTint": "#ff000000", "gradeOverlay": true]))
        #expect(pixel(neutral, 50) == bypass)
    }

    @Test(.requiresMetal) func halationOnlyWarmsWideScatter() throws {
        let r = try Renderer()
        let light = node("practical", "shape", ["fill": "#ffffff", "width": 30, "height": 30, "emissive": 3])
        func sample(_ amount: Double, levels: Int) throws -> (r: Int, g: Int, b: Int) {
            let post: JSONValue = [
                "bloom": ["intensity": 0.3, "halation": .number(amount), "levels": .number(Double(levels))]
            ]
            return pixel(try render(r, scene([light], post: post)), 130)
        }
        let plain = try sample(0, levels: 5), warm = try sample(1, levels: 5)
        #expect(plain.r == plain.b && warm.r > warm.g && warm.g > warm.b)
        #expect(try sample(0, levels: 2) == sample(1, levels: 2))
    }

    @Test(.requiresMetal) func hardwareBlendsUsePremultipliedCoverageAndRespectDepth() throws {
        let r = try Renderer()
        let back = node("surface", "shape", ["3d": true, "z": 40, "fill": "#999999"])
        let gray = RGBA.toLinear(0.6)
        for (mode, expected) in [
            ("add", gray * 1.5), ("screen", gray + gray * 0.5 * (1 - gray)), ("multiply", gray * (0.5 + gray * 0.5)),
        ] {
            var card = node("card", "shape", ["3d": true, "fill": "#999999", "opacity": 0.5, "blend": .string(mode)])
            let frame = try render(r, scene([card, back]))
            #expect(abs(RGBA.toLinear(Double(pixel(frame).r) / 255) - expected) < 0.006, "\(mode)")
            card.props["z"] = .value(80)
            let hidden = try render(r, scene([back, card]))
            #expect(pixel(hidden).r == 153)
        }
    }

    @Test(.requiresMetal) func cardDoesNotBlockPoolBehindIt() throws {
        let r = try Renderer()
        let camera: JSONValue = ["position": [100, -200, -200], "target": [100, 100, 0]]
        let spot = node("spot", "light", ["pool": ["radius": 90, "color": "#00ff00", "intensity": 1]])
        for mode in ["normal", "add", "multiply", "screen"] {
            let card = node(
                "disc", "shape",
                ["3d": true, "shape": "ellipse", "rotationX": 90, "y": 96, "blend": .string(mode), "fill": "#330000"])
            let p = pixel(try render(r, scene([card, spot], camera: camera)))
            #expect(mode == "normal" ? p.g < 10 : p.g > 235, "\(mode)")
        }
    }

    @Test(.requiresMetal) func blendedImageAndReliefTestDisplacedDepth() throws {
        let r = try Renderer()
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let ctx = try #require(ImageData.context(32, 32))
        for (name, red) in [("blue", 0.0), ("near", 1.0)] {
            ctx.setFillColor(CGColor(red: red, green: red, blue: 1, alpha: 1))
            ctx.fill(CGRect(x: 0, y: 0, width: 32, height: 32))
            let image = try #require(ctx.makeImage())
            try #require(ImageData.png(image)).write(to: dir.appendingPathComponent(name + ".png"))
        }
        let surface = node("surface", "shape", ["3d": true, "z": 50, "fill": "#ff0000"])
        var picture = node(
            "sprite", "image", ["3d": true, "blend": "screen", "src": "blue.png", "width": 80, "height": 80])
        func sample(_ n: Node) throws -> (r: Int, g: Int, b: Int) {
            pixel(try render(r, scene([n, surface]), assets: dir))
        }
        // Compare with the actual decoded PNG, including any colour profile conversion.
        let blue = pixel(try render(r, scene([picture]), assets: dir))
        let flat = try sample(picture)
        #expect(blue.b > 240 && blue.r < 80 && flat == (255, blue.g, blue.b))
        picture.props["z"] = .value(150)
        #expect(try sample(picture) == (255, 0, 0))
        picture.props["depth"] = .value("near.png")
        picture.props["depthAmount"] = .value(150)
        let displaced = try sample(picture)
        #expect(displaced == flat)
    }

    @Test(.requiresMetal) func fogUsesViewDistanceAndWorldHeight() throws {
        let r = try Renderer()
        let wall = node("wall", "shape", ["3d": true, "width": 500, "height": 500, "fill": "#ffffff"])
        func frame(_ fog: JSONValue, roll: Double = 0) throws -> CGImage {
            let camera: JSONValue = ["position": [100, 100, -300], "target": [100, 100, 0], "roll": .number(roll)]
            return try render(r, scene([wall], fog: fog, camera: camera))
        }
        let legacy = try frame(["near": 100, "far": 500])
        #expect(abs(pixel(legacy).r - 188) <= 1)
        let expFog = try frame(["near": 100, "far": 101, "density": 0.005])
        #expect(abs(RGBA.toLinear(Double(pixel(expFog).r) / 255) - exp(-1.0)) < 0.005)
        #expect(try pixel(frame(["near": 100, "density": 0])).r == 255)
        let fog: JSONValue = ["near": 100, "density": 0.005, "heightFalloff": 0.03, "horizonY": 100]
        let air = try frame(fog), rolled = try frame(fog, roll: 90)
        #expect(pixel(air, 100, 30).r > pixel(air, 100, 170).r + 60)
        #expect(pixel(air, 100, 170).r == pixel(expFog).r)
        #expect(pixel(rolled, 170).r > pixel(rolled, 30).r + 60)
    }

    @Test func criticCatchesSilentNoOpsAndMissingSources() {
        let bad = node(
            "bad", "shape", ["3d": true, "blend": "overlay", "effects": ["blur": 2], "adjust": ["contrast": 2]])
        let s = scene([bad], post: ["bloom": 0.5])
        func lighting(_ scene: Scene) -> [SceneIssue] {
            SceneCritic.analyze(scene, project: project).filter { $0.category == .contrast || $0.category == .space }
        }
        let issues = lighting(s)
        #expect(issues.allSatisfy { $0.severity == .warning })
        let report = SceneCritic.report(issues)
        for term in ["effects", "adjust", "overlay", "emissive", "tonemap"] { #expect(report.contains(term)) }
        #expect(issues.count == 3)
        let source = node("box", "box", ["size": [80, 80, 80], "front": ["emissive": 2]])
        let supported = node("good", "shape", ["3d": true, "blend": "screen"])
        #expect(lighting(scene([source, supported], post: bloom)).isEmpty)
        #expect(lighting(scene([], post: ["bloom": ["intensity": 0, "threshold": 1]])).isEmpty)
    }

    @Test func criticChecksReceiversAndOpenStages() {
        let light = node("light", "light", ["pool": ["intensity": 2, "blend": "light"]])
        let table = node("table", "box", ["size": [140, 20, 140], "y": 110, "color": "#080808"])
        let object = node("object", "box", ["size": [24, 24, 24], "color": "#121212"])
        let cover = node(
            "cover", "shape", ["3d": true, "rotationX": 90, "width": 60, "height": 60, "fill": "#010101", "y": 99])
        func report(_ nodes: [Node]) -> String {
            SceneCritic.report(SceneCritic.analyze(scene(nodes), project: project))
        }
        let dark = report([table, light, object])
        #expect(dark.contains("near-black") && dark.contains("tonemap") && dark.contains("very dark"))
        #expect(report([cover, light]).contains("occluded"))
        var shadow = cover
        shadow.props["blend"] = .value("multiply")
        #expect(!report([shadow, light]).contains("occluded"))
        var outside = cover
        outside.props["x"] = .value(180)
        #expect(!report([outside, light]).contains("occluded"))
    }

    @Test(.requiresMetal) func sampledContrastSkipsFadesAndWarnsOnce() throws {
        let s = scene([node("wall", "shape", ["3d": true, "fill": "#121212"])], post: ["fade": ["in": 0.5]])
        let frame = try render(Renderer(), s)
        let issues = SceneCritic.analyze(s, project: project, frames: [(0.1, frame), (0.6, frame), (1.5, frame)])
        let range = issues.filter { $0.message.contains("p95") }
        #expect(range.count == 1 && range.first?.time == 0.6)
    }
}
