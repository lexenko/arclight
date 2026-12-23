import Foundation
import Testing

@testable import ArclightCore
@testable import ArclightMCP

@Suite struct SceneCriticTests {
    @Test func detects2DClippingOverlapAndCleanSequentialBeats() {
        let project = Project(name: "Test", size: [1920, 1080], fps: 30)

        var clipped = Scene(id: "clip", duration: 3)
        clipped.background = .value("#101014")
        clipped.nodes = [
            Node(
                id: "off", type: "text",
                props: [
                    "text": .value("OFFSCREEN TITLE"), "size": .value(120), "x": .value(0), "y": .value(540),
                    "align": .value("left"),
                ]),
            Node(
                id: "clippedLeft", type: "text",
                props: [
                    "text": .value("LEFT CLIPPED"), "size": .value(110), "x": .value(40), "y": .value(300),
                    "align": .value("center"),
                ]),
        ]
        clipped.nodes[0].props["x"] = .value(-120)
        let clipIssues = SceneCritic.analyze(clipped, project: project)
        #expect(clipIssues.contains { $0.severity == .error && $0.node == "off" && $0.message.contains("clipped") })
        #expect(
            clipIssues.contains { $0.severity == .error && $0.node == "clippedLeft" && $0.message.contains("clipped") }
        )

        var overlap = Scene(id: "overlap", duration: 4)
        overlap.background = .value("#101014")
        var t1 = Node(
            id: "t1", type: "text",
            props: [
                "text": .value("FIRST BEAT"), "size": .value(96), "x": .value(960), "y": .value(540),
                "align": .value("center"),
            ])
        t1.start = 0; t1.end = 4
        var t2 = Node(
            id: "t2", type: "text",
            props: [
                "text": .value("SECOND BEAT"), "size": .value(96), "x": .value(960), "y": .value(548),
                "align": .value("center"),
            ])
        t2.start = 1.5; t2.end = 4
        overlap.nodes = [t1, t2]
        let overlapIssues = SceneCritic.analyze(overlap, project: project)
        #expect(overlapIssues.contains { $0.severity == .error && $0.message.contains("overlaps t1") })

        var sequential = overlap
        sequential.nodes[0].end = 1.5
        let seqIssues = SceneCritic.analyze(sequential, project: project)
        #expect(!seqIssues.contains { $0.message.contains("overlaps") })
    }

    @Test func detectsTinyTextAndLowContrast2D() {
        let project = Project(name: "Test", size: [1920, 1080], fps: 30)
        var scene = Scene(id: "tiny", duration: 3)
        scene.background = .value("#121216")
        var small = Node(
            id: "small", type: "text",
            props: [
                "text": .value("tiny note"), "size": .value(14), "color": .value("#18181D"),
                "x": .value(960), "y": .value(540), "align": .value("center"),
                "opacity": .value(1),
            ])
        small.props["y"] = .keys([Keyframe(t: 0, v: 540), Keyframe(t: 1, v: 530)])
        scene.nodes = [small]
        let issues = SceneCritic.analyze(scene, project: project)
        #expect(issues.contains { $0.severity == .warning && $0.node == "small" && $0.message.contains("very small") })
        #expect(issues.contains { $0.severity == .warning && $0.category == .contrast && $0.node == "small" })
    }

    @Test func detects3DSpaceCameraFloorFloatLightForgotten3DAndDarkGrain() {
        let project = Project(name: "Space", size: [1920, 1080], fps: 30)
        var scene = Scene(id: "room-bad", duration: 4)
        scene.background = .value("#050506")
        scene.camera = .value(["position": [960, 500, -700], "target": [960, 800, 1400], "fov": 45])
        scene.post = .value(["grain": 0.14])
        scene.nodes = [
            Node(
                id: "room", type: "box",
                props: [
                    "x": .value(960), "y": .value(540), "z": .value(1200),
                    "size": .value([2600, 1300, 3000]), "inside": .value(true), "color": .value("#101012"),
                ]),
            Node(
                id: "sunk", type: "box",
                props: [
                    "x": .value(900), "y": .value(1220), "z": .value(1400),
                    "size": .value([200, 200, 200]), "color": .value("#18181B"),
                ]),
            Node(
                id: "floater", type: "box",
                props: [
                    "x": .value(1250), "y": .value(600), "z": .value(1400),
                    "size": .value([140, 140, 140]), "color": .value("#18181B"),
                ]),
            Node(
                id: "lampPool", type: "light",
                props: [
                    "x": .value(900), "y": .value(700), "z": .value(1400),
                    "pool": .value(["radius": 200, "color": "#FFC890", "intensity": 2]),
                ]),
            Node(
                id: "flatLabel", type: "text",
                props: [
                    "text": .value("LABEL"), "size": .value(64), "x": .value(960), "y": .value(300),
                    "z": .value(800), "color": .value("#FFFFFF"), "align": .value("center"),
                ]),
        ]
        let issues = SceneCritic.analyze(scene, project: project)
        #expect(issues.contains { $0.severity == .error && $0.node == "camera" && $0.message.contains("outside room") })
        #expect(issues.contains { $0.severity == .error && $0.node == "sunk" && $0.message.contains("set y=1090") })
        #expect(issues.contains { $0.severity == .warning && $0.node == "floater" && $0.message.contains("floats") })
        #expect(
            issues.contains {
                $0.severity == .warning && $0.node == "lampPool" && $0.message.contains("floats in mid-air")
            })
        #expect(
            issues.contains { $0.severity == .warning && $0.node == "flatLabel" && $0.message.contains("\"3d\":true") })
        #expect(
            issues.contains { $0.severity == .warning && $0.category == .contrast && $0.message.contains("very dark") })
        #expect(issues.contains { $0.severity == .warning && $0.category == .contrast && $0.message.contains("grain") })
    }

    @Test func existingExamplesPassSceneCriticWithZeroErrors() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
        let examples = try FileManager.default
            .contentsOfDirectory(at: root.appendingPathComponent("Examples"), includingPropertiesForKeys: nil)
            .filter { $0.pathExtension == "arclight" }
        #expect(!examples.isEmpty)
        for url in examples {
            let store = try ProjectStore(url: url)
            for scene in store.orderedScenes {
                let all = SceneCritic.analyze(scene, project: store.project, expr: ExprEngine())
                let errors = all.filter { $0.severity == .error }
                #expect(
                    errors.isEmpty,
                    "\(url.lastPathComponent)/\(scene.id): \(errors.map(\.line).joined(separator: "; "))")
                if url.lastPathComponent == "studio-room.arclight" {
                    #expect(all.isEmpty, "studio-room should have 0 issues: \(all.map(\.line).joined(separator: "; "))")
                }
            }
        }
    }

    @Test func cameraKeyframeErrorsSuggestWholeObjectSyntax() {
        var s = Scene(id: "cam")
        s.camera = .value(["k": [["0", ["position": [0, 0, -100]]]], "fov": 40])
        let msgs = Validator.validate(s).map(\.message)
        #expect(msgs.contains { $0.contains("no sibling keys") })
    }

    @Test func quickstartMultiTopicAndEmptyInstructionsPrompt() throws {
        let qs = try #require(Guide.topic("quickstart"))
        #expect(qs.contains("# Quickstart"))
        #expect(qs.contains("library_search"))
        let combo = try #require(Guide.topic("quickstart,space"))
        #expect(combo.contains("# Quickstart") && combo.contains("# Spaces"))
        #expect(Guide.topic("quickstart,not-a-topic") == nil)
        #expect(Guide.topic("") == nil)

        let rendered = ChatPrompt.system(instructions: "", projectPath: "/tmp/p.arclight")
        #expect(rendered.contains(ChatPrompt.workflowSummary))
        #expect(!rendered.hasSuffix("Arclight's own notes for agents:\n"))

        let motionGuide = try #require(Guide.topic("motion"))
        #expect(motionGuide.contains("# Motion craft") && motionGuide.contains("Separate planes"))
    }

    @Test(arguments: [2.0, 2.03, 1.8]) func flagsSuccessivePlateCutsWithoutPrescribingTransitions(secondStart: Double) {
        let project = Project(name: "Slides", size: [1920, 1080], fps: 30)
        var scene = Scene(id: "slide", duration: 6)
        scene.background = .value("#000000")

        var g1 = Node(id: "g1", type: "group")
        g1.start = 0; g1.end = 2
        g1.props["scale"] = .keys([Keyframe(t: 0, v: 1), Keyframe(t: 2, v: 1.05)])

        var g2 = Node(id: "g2", type: "group")
        g2.start = secondStart; g2.end = 4
        g2.props["x"] = .keys([Keyframe(t: 0, v: 0), Keyframe(t: 2, v: 20)])

        var g3 = Node(id: "g3", type: "group")
        g3.start = 4; g3.end = 6

        let p1 = Node(id: "p1", type: "image", parent: "g1", props: ["src": .value("a.png")])
        let p2 = Node(id: "p2", type: "image", parent: "g2", props: ["src": .value("b.png")])
        let p3 = Node(id: "p3", type: "image", parent: "g3", props: ["src": .value("c.png")])
        let p4 = Node(id: "p4", type: "shape", parent: "g3", props: ["shape": .value("rect")])

        scene.nodes = [g1, p1, g2, p2, g3, p3, p4]
        let issues = SceneCritic.analyze(scene, project: project)
        let cuts = issues.filter { $0.category == .motion && $0.message.contains("successive cuts") }
        if secondStart == 2 {
            #expect(cuts.count == 1)
            #expect(cuts.first?.time == 4)
        } else {
            #expect(cuts.isEmpty)
        }
    }

    @Test func densityTreatsGroupedLettersAsOneReadingTask() {
        let project = Project(name: "Title", size: [1920, 1080], fps: 30)
        func warned(_ parts: [String], grouped: Bool = true, spacing: Double = 39) -> Bool {
            var scene = Scene(id: "lettering", duration: 2)
            scene.nodes = [Node(id: "word", type: "group")]
            for (index, part) in parts.enumerated() {
                scene.nodes.append(
                    Node(
                        id: "letter-\(index)", type: "text", parent: grouped ? "word" : nil,
                        props: [
                            "text": .value(.string(part)), "x": .value(.number(100 + spacing * Double(index))),
                            "y": .value(500), "size": .value(50),
                        ]))
            }
            return SceneCritic.analyze(scene, project: project).contains { $0.message.contains("simultaneous text") }
        }
        let letters = "ВМЕСТЕ".map(String.init)
        #expect(!warned(letters))
        #expect(warned(letters, grouped: false))
        #expect(warned(letters, spacing: 220))
        #expect(warned(["12", "34", "56", "78", "90", "13"]))
        #expect(warned(["1", "2", "3", "4", "5", "6"]))
    }

    @Test func oneMovingPartAgainstManyFixedLayersIsValid() {
        let project = Project(name: "Hold", size: [1920, 1080], fps: 24)
        var scene = Scene(id: "stage", duration: 4)
        scene.nodes = (0..<7).map { i in
            Node(
                id: "part-\(i)", type: "shape",
                props: [
                    "shape": .value("rect"), "x": .value(.number(120 + Double(i) * 220)), "y": .value(400),
                    "width": .value(100), "height": .value(100),
                ])
        }
        func motion() -> [SceneIssue] {
            SceneCritic.analyze(scene, project: project).filter { $0.category == .motion }
        }
        #expect(motion().contains { $0.message.contains("static scene") })
        scene.nodes[0].start = 1.5
        #expect(motion().isEmpty)
        scene.nodes[0].start = 0
        scene.nodes[0].props["y"] = .keys([Keyframe(t: 0, v: 400), Keyframe(t: 2, v: 650)])
        #expect(motion().isEmpty)
    }
}
