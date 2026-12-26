import Foundation
import Testing

@testable import ArclightCore
@testable import ArclightMCP

struct MixCheckTests {
    @Test func silentTimelineStillGetsAnArcReportWithoutInventingAnAudibleMaster() throws {
        let project = try TempProject("quiet", scenes: [Scene(id: "empty", duration: 0.3)])
        defer { project.remove() }
        let server = MCPServer(projectPath: project.url.path)
        let noArc = try server.toolText("mix_check", ["joined": true])
        #expect(noArc == "Joined mix has no audible clips")
        let withArc = try server.toolText("mix_check", ["joined": true, "arc": ["music": "none"]])
        #expect(withArc.hasPrefix(noArc + "\n"))
        #expect(withArc.contains("opts out of added music"))
        #expect(server.lastMixAudition == nil)
    }

    @Test func arcReviewUsesTheExportedLevelsAndFrameCounts() async throws {
        try await offPool {
            var scene = Scene(id: "s", duration: 0.81)
            scene.fps = 24
            let project = try TempProject("joined", scenes: [scene, Scene(id: "end", duration: 0.12)])
            defer { project.remove() }
            let server = MCPServer(projectPath: project.url.path)
            try server.toolText("sound_import", ["scene": "s", "sound": "foley-pad", "id": "touch", "at": 0])
            let plain = try server.toolText("mix_check", ["joined": true])
            let withArc = try server.toolText("mix_check", ["joined": true, "arc": ["music": "none"]])
            #expect(plain.hasPrefix("Joined master 0.96s"))
            #expect(withArc.hasPrefix(plain + "\n"))
            #expect(server.lastMixAudition == nil)
        }
    }

    @Test func batchValidatesEverySceneAndKeepsTheFirstOccurrenceOfEachID() throws {
        let project = try TempProject(
            "batch",
            scenes: [
                Scene(id: "long", duration: 4), Scene(id: "short", duration: 1),
            ])
        defer { project.remove() }
        let server = MCPServer(projectPath: project.url.path)
        let ids: JSONValue = ["long", "short", "long"]
        let report = try server.toolText("mix_check", ["scenes": ids, "from": -1, "to": 10])
        #expect(report.hasPrefix("mix_check 2 scenes — 0 with problems, 2 clean\nclean: long, short"))
        do {
            try server.toolText("mix_check", ["scenes": ids, "from": 1])
            Issue.record("A valid first scene must not mask an empty range on a later one")
        } catch let error as ToolError {
            #expect(error.description == "Empty analysis range for short")
        }
        #expect(throws: ToolError.self) {
            try server.toolText("mix_check", ["scene": "short", "from": 1])
        }
        #expect(throws: ToolError.self) {
            try server.toolText("mix_check", ["joined": true, "scene": "short"])
        }
    }
}
