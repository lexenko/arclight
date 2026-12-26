import Testing

@testable import ArclightCore
@testable import ArclightMCP

@Suite struct PreviewCleanupTests {
    @Test func directionCleanupPreservesConflictCopies() throws {
        var recovery = Scene(id: "recovered-1234")
        recovery.draft = true
        var preview = Scene(id: "look-a")
        preview.draft = true
        let project = try TempProject(scenes: [Scene(id: "main"), recovery, preview])
        defer { project.remove() }
        let server = MCPServer(projectPath: project.url.path, chat: true)
        let summary = server.projectSummary(project.store)
        #expect(!summary.contains("scene_delete"))
        let cleanup = try #require(summary.split(separator: "\n").first { $0.contains("preview drafts") })
        #expect(cleanup.hasSuffix("look-a") && !cleanup.contains(recovery.id))
        #expect(summary.contains(recovery.id))
        let context = ProjectScript.orientation(project.store, scene: "main")
        #expect(context.contains("look-a") && !context.contains(recovery.id))

        let delete = try #require(server.tools.first { $0.name == "scene_delete" })
        server.authorization.approve = { $0.capability == .delete && $0.detail == "look-a" }
        _ = try delete.run(["drafts": true])
        try project.store.reload()
        #expect(project.store.draftScenes.map(\.id) == [recovery.id])
        #expect(project.store.orderedScenes.map(\.id) == ["main"])

        // Only a recovery copy remains. Bulk cleanup needs no approval, explicit deletion still does.
        server.authorization.approve = { _ in false }
        _ = try delete.run(["drafts": true])
        let target: [String: JSONValue] = ["scene": .string(recovery.id)]
        #expect(throws: ToolError.self) { try delete.run(target) }
        server.authorization.approve = { $0.capability == .delete && $0.detail == "recovered-1234" }
        _ = try delete.run(target)
        try project.store.reload()
        #expect(project.store.draftScenes.isEmpty)
    }
}
