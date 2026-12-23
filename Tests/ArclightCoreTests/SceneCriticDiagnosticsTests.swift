import CoreGraphics
import Foundation
import Testing

@testable import ArclightCore

@Suite struct SceneCriticDiagnosticsTests {
    private let fullHD = Project(name: "Diag", size: [1920, 1080], fps: 30)
    private let ultraHD = Project(name: "Diag4K", size: [3840, 2160], fps: 30)

    private func scene(_ nodes: [Node], duration: Double = 3) -> Scene {
        var s = Scene(id: "diag", duration: duration)
        s.background = .value("#101014")
        s.nodes = nodes
        return s
    }

    private func imageNode(
        _ id: String, src: String, width: Double, height: Double, x: Double, y: Double
    ) -> Node {
        Node(
            id: id, type: "image",
            props: [
                "src": .value(.string(src)), "width": .value(.number(width)), "height": .value(.number(height)),
                "x": .value(.number(x)), "y": .value(.number(y)),
            ])
    }

    private func movingShape(
        _ id: String, x: Double, y: Double, width: Double = 200, height: Double = 200, dx: Double = 40,
        parent: String? = nil
    ) -> Node {
        Node(
            id: id, type: "shape", parent: parent,
            props: [
                "shape": .value("rect"), "width": .value(.number(width)), "height": .value(.number(height)),
                "fill": .value("#E0B060"),
                "x": .keys([Keyframe(t: 0, v: .number(x)), Keyframe(t: 3, v: .number(x + dx))]),
                "y": .value(.number(y)),
            ])
    }

    private func textNode(
        _ id: String, _ text: String, size: Double, x: Double, y: Double, color: String = "#FFFFFF"
    ) -> Node {
        Node(
            id: id, type: "text",
            props: [
                "text": .value(.string(text)), "font": .value("Helvetica-Bold"), "size": .value(.number(size)),
                "color": .value(.string(color)), "x": .value(.number(x)), "y": .value(.number(y)),
                "align": .value("center"),
            ])
    }

    private func frame(
        width: Int = 1920, height: Int = 1080, red: Double, green: Double, blue: Double, dots: Bool = false
    ) throws -> CGImage {
        let ctx = try #require(ImageData.context(width, height))
        ctx.setFillColor(CGColor(red: red, green: green, blue: blue, alpha: 1))
        ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
        if dots {
            ctx.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
            for y in stride(from: 6, to: height, by: 48) {
                for x in stride(from: 6, to: width, by: 48) {
                    ctx.fill(CGRect(x: x, y: y, width: 6, height: 6))
                }
            }
        }
        return try #require(ctx.makeImage())
    }

    private func duplicateIssues(_ issues: [SceneIssue]) -> [SceneIssue] {
        issues.filter { $0.category == .layout && $0.message.contains("duplicate hero images") }
    }

    private func competingIssues(_ issues: [SceneIssue]) -> [SceneIssue] {
        issues.filter { $0.category == .motion && $0.message.contains("foreground subjects move at once") }
    }

    @Test func warnsOnceForThreeSimultaneousOversizedDuplicates() {
        let nodes = (0..<3).map { i in
            imageNode(
                "hero\(i)", src: "hero.png", width: 600, height: 450, x: 360 + Double(i) * 600, y: 540)
        }
        let issues = SceneCritic.analyze(scene(nodes), project: fullHD)
        let dup = duplicateIssues(issues)
        #expect(dup.count == 1)
        let issue = dup[0]
        #expect(issue.severity == .warning && issue.time != nil)
        #expect(issue.message.contains("3 simultaneous oversized copies"))
        #expect(issue.message.contains("hero.png"))
        #expect(SceneCritic.analyze(scene(nodes), project: fullHD) == issues)
    }

    @Test func aRegisteredLightPassIsNotAnotherCopyOfTheSubject() {
        let a = imageNode("a", src: "paper.png", width: 600, height: 450, x: 360, y: 540)
        let b = imageNode("b", src: "paper.png", width: 600, height: 450, x: 960, y: 540)
        var light = imageNode("light", src: "paper.png", width: 600, height: 450, x: 960, y: 540)
        light.props["blend"] = .value("add")
        #expect(duplicateIssues(SceneCritic.analyze(scene([a, b, light]), project: fullHD)).isEmpty)
        light.props["x"] = .value(1560)
        #expect(duplicateIssues(SceneCritic.analyze(scene([a, b, light]), project: fullHD)).count == 1)
    }

    @Test func duplicateHeroIgnoresSmallPatternsTwoCopiesAndStaggeredCopies() {
        let small = (0..<4).map { i in
            imageNode("dot\(i)", src: "pattern.png", width: 120, height: 120, x: 400 + Double(i) * 300, y: 540)
        }
        #expect(duplicateIssues(SceneCritic.analyze(scene(small), project: fullHD)).isEmpty)

        let backdrop = (0..<3).map { i in
            imageNode(
                "bg\(i)", src: "paper.png", width: 1920, height: 1080, x: 960, y: 540)
        }
        #expect(duplicateIssues(SceneCritic.analyze(scene(backdrop), project: fullHD)).isEmpty)

        let pair = (0..<2).map { i in
            imageNode("hero\(i)", src: "hero.png", width: 600, height: 450, x: 360 + Double(i) * 600, y: 540)
        }
        #expect(duplicateIssues(SceneCritic.analyze(scene(pair), project: fullHD)).isEmpty)

        var a = imageNode("a", src: "hero.png", width: 600, height: 450, x: 360, y: 540)
        a.start = 0; a.end = 1.5
        var b = imageNode("b", src: "hero.png", width: 600, height: 450, x: 960, y: 540)
        b.start = 0; b.end = 1.5
        var c = imageNode("c", src: "hero.png", width: 600, height: 450, x: 1560, y: 540)
        c.start = 2; c.end = 3
        #expect(duplicateIssues(SceneCritic.analyze(scene([a, b, c]), project: fullHD)).isEmpty)
    }

    @Test func warnsForCompetingMotionOfFiveEqualForegroundSubjects() {
        let nodes = (0..<5).map { i in
            movingShape("s\(i)", x: 220 + Double(i) * 370, y: 540, width: 300, height: 300)
        }
        let issues = SceneCritic.analyze(scene(nodes), project: fullHD)
        let competing = competingIssues(issues)
        #expect(competing.count == 1)
        #expect(competing[0].severity == .warning)
        #expect(competing[0].message.contains("5 foreground subjects"))
        #expect(SceneCritic.analyze(scene(nodes), project: fullHD) == issues)
    }

    @Test func competingMotionRespectsHierarchyGroupingAndStillLayouts() {
        var hero = movingShape("hero", x: 960, y: 600, width: 700, height: 300, dx: 30)
        hero.props["y"] = .value(600)
        let small = (0..<4).map { i in
            movingShape("kid\(i)", x: 280 + Double(i) * 440, y: 200, width: 200, height: 200)
        }
        #expect(competingIssues(SceneCritic.analyze(scene([hero] + small), project: fullHD)).isEmpty)

        var group = Node(id: "g", type: "group")
        group.props["x"] = .keys([Keyframe(t: 0, v: 0), Keyframe(t: 3, v: 40)])
        let grouped = (0..<5).map { i in
            movingShape("g\(i)", x: 220 + Double(i) * 370, y: 540, width: 300, height: 300, parent: "g")
        }
        #expect(competingIssues(SceneCritic.analyze(scene([group] + grouped), project: fullHD)).isEmpty)

        let still = (0..<5).map { i in
            Node(
                id: "p\(i)", type: "shape",
                props: [
                    "shape": .value("rect"), "width": .value(300), "height": .value(300),
                    "fill": .value("#E0B060"), "x": .value(.number(220 + Double(i) * 370)), "y": .value(540),
                ])
        }
        #expect(competingIssues(SceneCritic.analyze(scene(still), project: fullHD)).isEmpty)

        let smallMovers = (0..<6).map { i in
            movingShape("m\(i)", x: 220 + Double(i) * 280, y: 540, width: 60, height: 60)
        }
        #expect(competingIssues(SceneCritic.analyze(scene(smallMovers), project: fullHD)).isEmpty)
    }

    @Test func warnsForUndersizedTextOn4KCanvas() throws {
        let small = scene([textNode("note", "NOTE", size: 30, x: 1920, y: 1080)])
        let issues = SceneCritic.analyze(small, project: ultraHD)
        let issue = try #require(
            issues.first { $0.node == "note" && $0.category == .layout && $0.message.contains("undersized") })
        #expect(issue.severity == .warning)
        #expect(issue.message.contains("4K"))
        #expect(issue.message.contains("48px recommended"))
        #expect(!issues.contains { $0.node == "note" && $0.message.contains("very small") })

        let ok = scene([textNode("title", "BIG TITLE", size: 64, x: 1920, y: 1080)])
        #expect(
            !SceneCritic.analyze(ok, project: ultraHD).contains {
                $0.node == "title" && $0.message.contains("undersized")
            })
        let hd = scene([textNode("normal", "NORMAL", size: 30, x: 960, y: 540)])
        #expect(
            !SceneCritic.analyze(hd, project: fullHD).contains {
                $0.node == "normal" && $0.message.contains("undersized")
            })
    }

    @Test func sampledPixelsDetectLowContrastOnImageBackedTextAndIgnorePatterns() throws {
        let photo = imageNode("photo", src: "photo.png", width: 1920, height: 1080, x: 960, y: 540)
        let title = textNode("title", "HEADLINE", size: 120, x: 960, y: 540)
        let s = scene([photo, title])

        let base = SceneCritic.analyze(s, project: fullHD)
        #expect(!base.contains { $0.category == .contrast && $0.node == "title" })

        let light = try frame(red: 0.82, green: 0.82, blue: 0.82)
        let low = SceneCritic.analyze(s, project: fullHD, frames: [(time: 1.0, image: light)])
        let issue = try #require(low.first { $0.category == .contrast && $0.node == "title" })
        #expect(issue.severity == .warning)
        #expect(issue.message.contains("sampled rendered pixels"))

        let dark = try frame(red: 0.03, green: 0.03, blue: 0.03)
        #expect(
            !SceneCritic.analyze(s, project: fullHD, frames: [(time: 1.0, image: dark)]).contains {
                $0.category == .contrast && $0.node == "title"
            })

        let dotted = try frame(red: 0.03, green: 0.03, blue: 0.03, dots: true)
        #expect(
            !SceneCritic.analyze(s, project: fullHD, frames: [(time: 1.0, image: dotted)]).contains {
                $0.category == .contrast && $0.node == "title"
            })
    }
}
