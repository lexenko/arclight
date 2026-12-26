import CoreGraphics
import Foundation
import Testing

@testable import ArclightCore
@testable import ArclightMCP

extension DraftReviewTests {
    @Test func contactWindowUsesNativeFramesAndClampsAtBoundaries() throws {
        #expect(try ReviewFrameGrid(duration: 1, fps: 25).contactTimes() == [0, 0.32, 0.64, 0.96])
        #expect(try ReviewFrameGrid(duration: 0.09, fps: 25).contactTimes() == [0, 0.04, 0.08])
        #expect(throws: ToolError.self) { try ReviewFrameGrid(duration: .infinity, fps: 30).contactTimes() }
        let fps = 24000.0 / 1001
        let center = try ReviewFrameGrid(duration: 1, fps: fps).contactTimes(around: 0.501)
        #expect(center == (10...14).map { Double($0) / fps })
        #expect(try ReviewFrameGrid(duration: 1, fps: 25).contactTimes(around: 0) == [0, 0.04, 0.08])
        #expect(try ReviewFrameGrid(duration: 1, fps: 25).contactTimes(around: 1) == [0.88, 0.92, 0.96])
        #expect(try ReviewFrameGrid(duration: 0.01, fps: 25).contactTimes(around: 0) == [0])
        for seconds in [-0.1, 1.1, Double.nan, .infinity] {
            #expect(throws: ToolError.self) { try ReviewFrameGrid(duration: 1, fps: fps).contactTimes(around: seconds) }
        }
        #expect(throws: ToolError.self) { try ReviewFrameGrid(duration: 1, fps: 0).contactTimes(around: 0) }
    }

    @Test func movingDraftStudiesRespectScopeAndActualSamples() throws {
        let project = try TempProject("contact-window")
        defer { project.remove() }
        let server = MCPServer(projectPath: project.url.path, chat: true)
        let create = try #require(server.tools.first { $0.name == "scene_create" })
        let render = try #require(server.tools.first { $0.name == "render_frames" })
        for id in ["work", "real"] {
            _ = try create.run([
                "id": .string(id), "draft": .bool(id == "work"), "duration": 2,
                "nodes": [["id": "title", "type": "text", "text": "Film", "x": 160, "y": 160]],
            ])
        }
        func images(_ args: [String: JSONValue]) throws -> Int {
            let result = try render.run(args)
            let count = result.filter { $0["type"] == "image" }.count
            let caption = result.compactMap { $0["text"]?.string }.joined()
            #expect(caption.contains("grayscale") == (count == 2))
            return count
        }
        #expect(try images(["scene": "work", "around": 1]) == 2)
        #expect(try images(["scene": "work", "around": 1, "values": false]) == 1)
        #expect(try images(["scene": "real", "around": 1]) == 1)
        #expect(try images(["scene": "real", "time": 0.5, "values": true]) == 2)
        #expect(try images(["shots": [["scene": "work", "times": [0, 0.5, 1]]]]) == 2)
        #expect(
            try images(["shots": [["scene": "work", "times": [0, 0.5, 1]], ["scene": "real", "times": [0.5]]]]) == 1)
        for key in ["time", "times", "region", "focus", "shots"] {
            #expect(throws: ToolError.self) { try render.run(["scene": "work", "around": 1, key: 0]) }
        }
        #expect(throws: ToolError.self) { try render.run(["scene": "work", "around": "later"]) }
        #expect(throws: ToolError.self) { try render.run(["scene": "work", "values": true, "focus": "title"]) }
    }

    @Test func compareSingleFramesAcrossDraftsOnly() throws {
        let project = try TempProject("compare-looks")
        defer { project.remove() }
        let server = MCPServer(projectPath: project.url.path, chat: true)
        let create = try #require(server.tools.first { $0.name == "scene_create" })
        let render = try #require(server.tools.first { $0.name == "render_frames" })
        for id in ["one", "two", "real"] {
            _ = try create.run([
                "id": .string(id), "draft": .bool(id != "real"), "duration": 2,
                "nodes": [["id": "title", "type": "text", "text": "Frame", "x": 120, "y": 100]],
            ])
        }
        func inspect(_ second: String, times: JSONValue = [0.5]) throws -> String {
            try render.run([
                "shots": [["scene": "one", "times": [0.5]], ["scene": .string(second), "times": times]]
            ]).compactMap { $0["text"]?.string }.joined()
        }
        #expect(try inspect("two").contains(ArtDirection.comparisonReview))
        #expect(try inspect("real").contains(ArtDirection.stillReview))
        #expect(try inspect("two", times: [0.5, 1.5]).contains(ArtDirection.sequenceReview))
        let ask = try #require(server.tools.first { $0.name == "ask_choice" })
        _ = try ask.run([
            "stage": "look", "question": "Which?",
            "options": [
                ["title": "Current", "visual": ["scene": "real", "time": 0.5]],
                ["title": "Proposed", "visual": ["scene": "one", "time": 0.5]],
            ],
        ])
    }

    @Test func smallStudiesKeepFramingAndLeaveTheImageUnlabelled() throws {
        let context = try #require(ImageData.context(240, 480))
        context.setFillColor(CGColor(red: 0.9, green: 0.3, blue: 0.1, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: 240, height: 480))
        let image = try #require(context.makeImage())
        let proof = try ImageData.decode(DraftImages.valueStudy([image]))
        #expect(proof.width == 90)
        #expect(proof.height == 180)
        let pixels = try #require(ImageData.context(proof.width, proof.height))
        pixels.draw(proof, in: CGRect(x: 0, y: 0, width: proof.width, height: proof.height))
        let data = try #require(pixels.data?.assumingMemoryBound(to: UInt8.self))
        defer { withExtendedLifetime(pixels) {} }
        let mid = Int(data[90 * pixels.bytesPerRow + 45 * 4])
        #expect((1...254).contains(mid))
        for y in [0, 90, 179] {
            for x in [0, 45, 89] {
                let i = y * pixels.bytesPerRow + x * 4
                #expect((0...2).allSatisfy { abs(Int(data[i + $0]) - mid) <= 2 })
            }
        }
    }

    @Test func lookComparisonUsesOneCurrentSheetAndASeparateSmallProof() throws {
        let p = try TempProject("look-proof")
        defer { p.remove() }
        let server = MCPServer(projectPath: p.url.path, chat: true)
        @discardableResult func call(_ name: String, _ args: [String: JSONValue]) throws -> [JSONValue] {
            try #require(server.tools.first { $0.name == name }).run(args)
        }
        for id in ["one", "two", "three"] {
            try call(
                "scene_create",
                [
                    "id": .string(id), "draft": true, "duration": 2,
                    "nodes": [["id": "title", "type": "text", "text": "Film", "x": 160, "y": 160]],
                ])
            let single = try call("render_frames", ["scene": .string(id), "times": [0.5]])
            #expect(single.filter { $0["type"] == "image" }.count == 1)
        }
        let card: [String: JSONValue] = [
            "stage": "look", "question": "Which?",
            "options": [
                ["title": "One", "visual": ["scene": "one", "time": 0.5]],
                ["title": "Two", "visual": ["scene": "two", "time": 0.5]],
                ["title": "Three", "visual": ["scene": "three", "time": 0.5]],
            ],
        ]
        let a: JSONValue = ["scene": "one", "times": [0.5]]
        let b: JSONValue = ["scene": "two", "times": [0.5]]
        let c: JSONValue = ["scene": "three", "times": [0.5]]
        #expect(throws: ToolError.self) { try call("ask_choice", card) }
        for pair in [[a, b], [a, c], [b, c]] {
            try call("render_frames", ["shots": .array(pair)])
        }
        try call("render_frames", ["shots": [a, b, ["scene": "three", "times": [0.7]]]])
        #expect(throws: ToolError.self) { try call("ask_choice", card) }
        let result = try call("render_frames", ["shots": [c, b, a]])
        let images = result.compactMap { $0["data"]?.string }
        #expect(images.count == 2)
        let data = try #require(images.last.flatMap { Data(base64Encoded: $0) })
        let proof = try ImageData.decode(data)
        #expect(proof.width == 364)
        #expect(proof.height <= 364)
        try call("render_frames", ["scene": "one", "times": [0.5]])
        try call("ask_choice", card)
        try call("scene_apply", ["scene": "two", "ops": [["op": "set", "id": "title", "text": "Edit"]]])
        try call("render_frames", ["scene": "two", "times": [0.5]])
        #expect(throws: ToolError.self) { try call("ask_choice", card) }
        try call("render_frames", ["shots": [a, b, c]])
        try call("ask_choice", card)
    }
}
