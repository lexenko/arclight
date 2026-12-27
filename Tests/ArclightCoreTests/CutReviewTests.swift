import Foundation
import Testing

@testable import ArclightCore
@testable import ArclightMCP

@Suite struct CutReviewTests {
    @Test func overviewUsesWholeFramesAndIncludesBothEndsOnce() throws {
        #expect(try ReviewFrameGrid(duration: 0.01, fps: 24).overview == [0])
        #expect(try ReviewFrameGrid(duration: 0.09, fps: 25).overview == [0, 0.04, 0.08])
        // The overview rounds down. A four-pose contact sheet rounds to the nearest third.
        let grid = try ReviewFrameGrid(duration: 1, fps: 12)
        #expect(grid.overview == [0, 3, 7, 11].map { Double($0) / 12 })
        #expect(try grid.contactTimes() == [0, 4, 7, 11].map { Double($0) / 12 })
        let fps = 24_000.0 / 1001
        let partial = try ReviewFrameGrid(duration: 9.5, fps: fps)
        #expect(partial.overview.count == 10)
        #expect(partial.overview.last == 227 / fps)
        let limit = try ReviewFrameGrid(duration: SafeNumber.maxDuration, fps: SafeNumber.maxFPS)
        let times = limit.overview
        #expect(times.count == 18)
        #expect(zip(times, times.dropFirst()).allSatisfy { $0 < $1 })
        #expect(times.last == Double(limit.count - 1) / limit.fps)
    }

    @Test func malformedGridFailsBeforeAnyConversionToFrameIndices() {
        for value in [0.0, -1, .nan, .infinity, -Double.infinity, 1e200] {
            #expect(throws: ToolError.self) { try ReviewFrameGrid(duration: value, fps: 24) }
            #expect(throws: ToolError.self) { try ReviewFrameGrid(duration: 2, fps: value) }
        }
        #expect(throws: ToolError.self) {
            try ReviewFrameGrid(duration: SafeNumber.maxDuration.nextUp, fps: 24)
        }
        #expect(throws: ToolError.self) {
            try ReviewFrameGrid(duration: 1, fps: SafeNumber.maxFPS.nextUp)
        }
    }

    @Test(.requiresMetal) func malformedScenesCannotSaveASheetOrClearAPendingReview() throws {
        var rate = Scene(id: "rate", duration: 1)
        rate.fps = 1e200
        let project = try TempProject(scenes: [rate, Scene(id: "length", duration: 1e200)])
        defer { project.remove() }
        let server = MCPServer(projectPath: project.url.path, chat: true)
        let review = try #require(server.tools.first { $0.name == "review_cut" })
        let frames = try #require(server.tools.first { $0.name == "render_frames" })
        let file = project.url.appendingPathComponent("sheet.png")
        for id in ["length", "rate"] {
            let revision = try project.store.scene(id).rev
            server.pendingCutReviews[id] = revision
            #expect(throws: ToolError.self) { try review.run(["scene": .string(id)]) }
            #expect(throws: ToolError.self) {
                try frames.run(["scene": .string(id), "times": [0], "save": .string(file.path)])
            }
            #expect(throws: ToolError.self) {
                try frames.run(["shots": [["scene": .string(id), "times": [0]]], "save": .string(file.path)])
            }
            #expect(!FileManager.default.fileExists(atPath: file.path))
            #expect(!server.reviewedScenes.contains(id))
            #expect(server.pendingCutReviews[id] == revision)
        }
    }

    @Test(.requiresMetal) func reviewUsesOneRevisionAndKeepsAnyNewerRequestPending() async throws {
        try await offPool {
            var scene = Scene(id: "long", duration: 181)
            scene.size = [160, 90]
            scene.camera = .keys(
                [0.0, 500, 505, 1000].enumerated().map { i, x in
                    Keyframe(
                        t: Double(i) * 0.5, v: ["position": [.number(x), 45, -1000], "target": [.number(x), 45, 0]])
                })
            let project = try TempProject(scenes: [scene])
            defer { project.remove() }
            let server = MCPServer(projectPath: project.url.path, chat: true)
            let review = try #require(server.tools.first { $0.name == "review_cut" })
            let rev = try project.store.scene(scene.id).rev
            server.pendingCutReviews[scene.id] = rev + 1
            let blocks = try review.run(["scene": .string(scene.id), "arc": ["music": "none"]])
            #expect(blocks.compactMap { $0["type"]?.string } == ["image", "text", "image", "text", "text"])
            let captions = blocks.compactMap { $0["text"]?.string }
            #expect(captions.allSatisfy { $0.hasPrefix("long rev \(rev) ") })
            #expect(captions.last?.contains("Sound arc unverified") == true)
            #expect(captions.joined().components(separatedBy: "Camera speed changes abruptly").count == 2)
            #expect(server.pendingCutReviews[scene.id] == rev + 1)
        }
    }
}
