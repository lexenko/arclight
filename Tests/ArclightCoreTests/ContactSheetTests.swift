import CoreGraphics
import Foundation
import Testing

@testable import ArclightCore
@testable import ArclightMCP

private func solid(_ w: Int, _ h: Int) throws -> CGImage {
    let ctx = try #require(ImageData.context(w, h))
    ctx.setFillColor(CGColor(red: 0.3, green: 0.6, blue: 0.9, alpha: 1))
    ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))
    return try #require(ctx.makeImage())
}

private func boxScene(_ id: String, x: Double = 200, y: Double = 150) -> Scene {
    var s = Scene(id: id, duration: 2)
    s.background = .value("#101014")
    s.nodes = [
        Node(
            id: "box", type: "shape",
            props: [
                "shape": .value("rect"), "width": .value(40), "height": .value(40),
                "x": .value(.number(x)), "y": .value(.number(y)), "fill": .value("#FFFFFF"),
            ])
    ]
    return s
}

@Suite struct ContactSheetHelperTests {
    @Test func downscaledCapsLongEdgeAndKeepsAspect() throws {
        let big = try solid(2560, 1440)
        let out = ContactSheet.downscaled(big, maxEdge: 1280)
        #expect(max(out.width, out.height) == 1280)
        #expect(out.width == 1280 && out.height == 720)
    }

    @Test func downscaledLeavesFittingImagesUnchanged() throws {
        let small = try solid(640, 360)
        let out = ContactSheet.downscaled(small, maxEdge: 1280)
        #expect(out.width == 640 && out.height == 360)
        let exact = try solid(1280, 720)
        #expect(ContactSheet.downscaled(exact, maxEdge: 1280).width == 1280)
    }

    @Test func nodeBoundsMatchesCanvasRect() throws {
        let scene = boxScene("a", x: 200, y: 150)
        let project = Project(name: "p", size: [1920, 1080])
        let r = try #require(ContactSheet.nodeBounds(scene, project: project, node: "box", time: 0.5))
        #expect(abs(r.midX - 200) < 1 && abs(r.midY - 150) < 1)
        #expect(abs(r.width - 40) < 1 && abs(r.height - 40) < 1)
    }

    @Test func nodeBoundsNilWhenHiddenOrUnknown() throws {
        var scene = boxScene("a")
        scene.nodes[0].start = 1
        scene.nodes[0].end = 2
        let project = Project(name: "p", size: [1920, 1080])
        #expect(ContactSheet.nodeBounds(scene, project: project, node: "box", time: 0.5) == nil)
        #expect(ContactSheet.nodeBounds(scene, project: project, node: "nope", time: 1.5) == nil)
    }
}

@Suite(.requiresMetal) struct RenderFramesToolTests {
    private func server(_ scenes: [Scene]) throws -> (MCPServer, TempProject) {
        let p = try TempProject("contact-sheet", scenes: scenes)
        return (MCPServer(projectPath: p.url.path), p)
    }

    private func run(_ server: MCPServer, _ args: [String: JSONValue]) throws -> [JSONValue] {
        let tool = try #require(server.tools.first { $0.name == "render_frames" })
        return try tool.run(args)
    }

    private func failure(_ server: MCPServer, _ args: [String: JSONValue]) -> String? {
        do { _ = try run(server, args); return nil } catch { return "\(error)" }
    }

    private func image(_ content: [JSONValue]) throws -> CGImage {
        let b64 = try #require(content.first?["data"]?.string)
        let data = try #require(Data(base64Encoded: b64))
        return try ImageData.decode(data)
    }

    @Test func legacySingleSceneReturnsJpegAndCriticCaption() throws {
        let (sv, p) = try server([boxScene("a")])
        defer { p.remove() }
        let out = try run(sv, ["scene": "a", "times": [0.5], "scale": 0.5])
        #expect(out.first?["mimeType"]?.string == "image/jpeg")
        let caption = try #require(out.last?["text"]?.string)
        #expect(caption.contains("a rev") && caption.contains("t=0.5"))
    }

    @Test func exactTimeReturnsOnlyTheRequestedFrame() throws {
        let (sv, p) = try server([boxScene("a")])
        defer { p.remove() }
        let out = try run(sv, ["scene": "a", "time": 0.375, "scale": 0.25])
        let caption = try #require(out.last?["text"]?.string)
        #expect(caption.split(separator: "\n").first?.hasSuffix("at t=0.375") == true)
        let sequence = try run(sv, ["scene": "a", "time": 0, "times": [0.1, 0.2], "scale": 0.25])
        #expect(sequence.last?["text"]?.string?.contains("at t=0.1, 0.2") == true)
    }

    @Test func returnedSheetIsCappedButSavedFileKeepsFullResolution() throws {
        let (sv, p) = try server([boxScene("a")])
        defer { p.remove() }
        let save = p.url.appendingPathComponent("sheet.png")
        let out = try run(
            sv, ["scene": "a", "times": [0.2, 0.5, 0.8, 1.0], "scale": 1, "save": .string(save.path)])
        let returned = try image(out)
        #expect(max(returned.width, returned.height) == ContactSheet.maxReturnEdge)
        let saved = try ImageData.load(save)
        // 4 frames at scale 1 tile to 2x2 of 1920x1080 with a 4px gap.
        #expect(saved.width == 3844 && saved.height == 2164)
    }

    @Test func singleSceneSeparatesInspectedFramesFromNextBatch() throws {
        let (sv, p) = try server([boxScene("a")])
        defer { p.remove() }
        let times = (0..<16).map { JSONValue.number(Double($0) / 10) }
        let out = try run(sv, ["scene": "a", "times": .array(times), "scale": 0.1])
        let caption = try #require(out.last?["text"]?.string)
        #expect(caption.split(separator: "\n").first?.hasSuffix("0.7, 0.8") == true)
        #expect(caption.contains("7 frames omitted (budget 9)"))
        #expect(caption.contains("times=[0.9, 1, 1.1, 1.2, 1.3, 1.4, 1.5]"))
        let full = try run(sv, ["scene": "a", "times": .array(Array(times.prefix(9))), "scale": 0.1])
        #expect(full.last?["text"]?.string?.contains("omitted") == false)
    }

    @Test func crossSceneSheetLabelsEveryScene() throws {
        let (sv, p) = try server([boxScene("a"), boxScene("b", x: 400, y: 300)])
        defer { p.remove() }
        let shots: JSONValue = [["scene": "a", "times": [0.5]], ["scene": "b", "times": [0.5]]]
        let out = try run(sv, ["shots": shots, "scale": 0.3])
        #expect(out.first?["mimeType"]?.string == "image/jpeg")
        let caption = try #require(out.last?["text"]?.string)
        #expect(caption.contains("a rev") && caption.contains("b rev"))
    }

    @Test func crossSceneRejectsTooManyScenes() throws {
        let (sv, p) = try server([boxScene("a")])
        defer { p.remove() }
        let shots = (0...ContactSheet.maxScenes).map { _ in ["scene": "a"] as [String: JSONValue] }
        let err = try #require(failure(sv, ["shots": .array(shots.map { .object($0) })]))
        #expect(err.contains("too many scenes"))
    }

    @Test func crossSceneCapsFrameBudgetAndReportsOmitted() throws {
        let (sv, p) = try server([boxScene("a")])
        defer { p.remove() }
        let times = (0..<20).map { JSONValue.number(Double($0) * 0.05) }
        let out = try run(
            sv, ["shots": [["scene": "a", "times": .array(times)]], "scale": 0.1])
        let caption = try #require(out.last?["text"]?.string)
        #expect(caption.contains("omitted (budget \(ContactSheet.maxFrames))"))
        #expect(caption.split(separator: "\n").first?.hasSuffix("0.5, 0.55") == true)
    }

    @Test func regionReturnsNativeLosslessPngCrop() throws {
        let (sv, p) = try server([boxScene("a")])
        defer { p.remove() }
        let out = try run(sv, ["scene": "a", "region": [10, 20, 100, 80], "time": 0.5])
        #expect(out.first?["mimeType"]?.string == "image/png")
        let crop = try image(out)
        #expect(crop.width == 100 && crop.height == 80)
        let note = try #require(out.last?["text"]?.string)
        #expect(note.contains("native 1:1") && note.contains("region"))
    }

    @Test func regionClampsToCanvasAndInspectionBound() throws {
        let (sv, p) = try server([boxScene("a")])
        defer { p.remove() }
        let out = try run(sv, ["scene": "a", "region": [0, 0, 5000, 5000], "time": 0.5])
        let crop = try image(out)
        #expect(crop.width == ContactSheet.maxInspectionEdge)
        #expect(crop.height == 720)
    }

    @Test func focusCropsAroundNodeBounds() throws {
        let (sv, p) = try server([boxScene("a", x: 200, y: 150)])
        defer { p.remove() }
        let out = try run(sv, ["scene": "a", "focus": "box", "time": 0.5])
        #expect(out.first?["mimeType"]?.string == "image/png")
        let crop = try image(out)
        // 40x40 node + 8px padding on each side.
        #expect(crop.width == 56 && crop.height == 56)
    }

    @Test func focusUnknownNodeErrors() throws {
        let (sv, p) = try server([boxScene("a")])
        defer { p.remove() }
        let err = try #require(failure(sv, ["scene": "a", "focus": "nope", "time": 0.5]))
        #expect(err.contains("no node"))
    }

    @Test func criticErrorsArePreservedInTheCaption() throws {
        var s = Scene(id: "bad", duration: 2)
        s.background = .value("#101014")
        s.nodes = [
            Node(
                id: "off", type: "shape",
                props: [
                    "shape": .value("rect"), "width": .value(40), "height": .value(40),
                    "x": .value(-500), "y": .value(540), "fill": .value("#FFFFFF"),
                ])
        ]
        let (sv, p) = try server([s])
        defer { p.remove() }
        let out = try run(sv, ["scene": "bad", "scale": 0.25])
        let caption = try #require(out.last?["text"]?.string)
        #expect(caption.contains("critic errors"))
    }
}
