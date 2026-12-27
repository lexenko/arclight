import Testing

@testable import ArclightCore
@testable import ArclightMCP

@Suite struct FilmDirectionTests {
    @Test func writersCanStartBeforeOpeningAProject() throws {
        let server = MCPServer(projectPath: nil)
        let tool = try #require(server.advertisedTools().first { $0.name == "guide" })
        #expect(tool.readOnly && tool.description.contains("story,world"))
        #expect(!Guide.externalInstructions.contains("workspace_tool"))
        #expect(!Guide.externalInstructions.contains("ask_choice"))
        // A client may commission a whole film without ever calling guide.
        #expect(Guide.externalInstructions.contains(Guide.filmStart))
        #expect(Guide.filmStart.contains("Before writing or delegating the script"))
        #expect(Guide.filmStart.contains("visible action and sound or silence"))
        #expect(Guide.filmStart.contains("existing recipe"))
        for entry in ["system", "codex", "mcp", "quickstart"] {
            let instructions = try #require(MCPServer.promptPreview(entry))
            #expect(instructions.contains("story,world"))
        }
        let index = try server.toolText("guide")
        #expect(index.hasPrefix(Guide.filmStart))
        let story = try server.toolText("guide", ["topic": "story"])
        #expect(story.contains("approved") && story.contains("silent"))
        #expect(story.contains("script work alone") && story.contains("export"))
        #expect(Guide.topic("screenplay,story,script") == story)
        let film = try server.toolText("guide", ["topic": "story,world"])
        #expect(film == story + "\n\n" + Guide.world)
        #expect(film == MCPServer.promptPreview("film"))
        #expect(film == MCPServer.promptPreview("story,world"))
        #expect(server.store == nil)
    }

    @Test func newFilmHintLeavesExistingScriptsAndUnrelatedWorkAlone() throws {
        let project = try TempProject("new-film")
        defer { project.remove() }
        let server = MCPServer(projectPath: project.url.path)
        #expect(try server.toolText("project_get").contains(Guide.filmStart))
        let chat = MCPServer(projectPath: project.url.path, chat: true)
        #expect(try !chat.toolText("project_get").contains(Guide.filmStart))
        var settings = project.store.project
        settings.workspace = "thumbnail"
        try project.store.update(project: settings)
        #expect(!server.projectSummary(project.store).contains(Guide.filmStart))
        try ProjectScript.save("Keep this ending.", project: project.url)
        let summary = try server.toolText("project_get")
        #expect(summary.contains("script_get") && !summary.contains(Guide.filmStart))
        let advice = try server.toolText("guide", ["topic": "story,world", "treatment": "A speculative idea"])
        #expect(advice == Guide.topic("story,world"))
        #expect(ProjectScript.read(project.url) == "Keep this ending.")
        #expect(project.store.orderedScenes.isEmpty)
    }
}
