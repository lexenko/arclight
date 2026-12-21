import CoreGraphics
import Foundation
import Testing

@testable import ArclightCore
@testable import ArclightEditor
@testable import ArclightMCP

@Suite(.serialized) struct StyleLibraryTests {
    private func samplePNGBytes() -> Data {
        let ctx = ImageData.context(16, 16)!
        ctx.setFillColor(CGColor(srgbRed: 0.9, green: 0.4, blue: 0.1, alpha: 1))
        ctx.fill(CGRect(x: 0, y: 0, width: 16, height: 16))
        return ImageData.png(ctx.makeImage()!)!
    }

    @Test func projectAndCrossProjectStylePersistenceWithReferences() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("style-lib-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: root) }
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)

        let libDir = root.appendingPathComponent("library-styles")
        let projAURL = root.appendingPathComponent("ProjectA.arclight")
        let projBURL = root.appendingPathComponent("ProjectB.arclight")
        let storeA = try ProjectStore.create(at: projAURL, name: "ProjectA")
        let storeB = try ProjectStore.create(at: projBURL, name: "ProjectB")

        try samplePNGBytes().write(to: storeA.assetsURL.appendingPathComponent("woodcut-ref.png"))

        try StyleLibrary.withOverrideLibraryDir(libDir) {
            #expect(StyleLibrary.readProject(storeA.url) == nil)
            #expect(StyleLibrary.all().isEmpty)

            let style = StyleProfile(
                name: "1920s Berlin Woodcut",
                summary: "Stark German expressionist woodcut engravings",
                medium: "Carved woodblock engraving, heavy ink, fine hatching",
                palette: "Deep black #000000, warm ivory #F2EAD8, burnt orange #D45B27",
                composition: "Diagonal light shafts, deep silhouette foreground",
                motion: "Separate planes drifting with shadows and light masks",
                avoid: ["flat silhouettes", "neon gradients"],
                promptPrefix: "1920s German expressionist woodcut engraving, ivory ink on pitch black",
                themeTokens: ["bg": .string("#000000"), "fg": .string("#F2EAD8"), "accent": .string("#D45B27")],
                references: ["woodcut-ref.png"]
            )
            try StyleLibrary.writeProject(style, project: storeA.url)
            let readBack = try #require(StyleLibrary.readProject(storeA.url))
            #expect(readBack.name == "1920s Berlin Woodcut")
            #expect(readBack.avoid == ["flat silhouettes", "neon gradients"])
            #expect(
                readBack.promptBlock(projectAssetsURL: storeA.assetsURL).contains(
                    storeA.assetsURL.appendingPathComponent("woodcut-ref.png").path))

            let saved = try StyleLibrary.saveToLibrary(readBack, fromProject: storeA.url)
            #expect(StyleLibrary.all().map(\.id) == [saved.id])
            #expect(
                FileManager.default.fileExists(
                    atPath: StyleLibrary.referenceDir(for: saved.id).appendingPathComponent("woodcut-ref.png").path))

            let applied = try StyleLibrary.applyToProject(saved.id, store: storeB, mergeTheme: true)
            #expect(applied.style.name == "1920s Berlin Woodcut")
            #expect(applied.importedRefs == ["woodcut-ref.png"])
            #expect(
                FileManager.default.fileExists(atPath: storeB.assetsURL.appendingPathComponent("woodcut-ref.png").path))
            #expect(StyleLibrary.readProject(storeB.url)?.references == ["woodcut-ref.png"])
            try storeB.reload()
            #expect(storeB.project.theme["accent"] == .string("#D45B27"))

            try StyleLibrary.writeProject(nil, project: storeA.url)
            #expect(StyleLibrary.readProject(storeA.url) == nil)
        }
    }

    @Test func mcpStyleToolsAndScenePromptsCarryStyleAndInspectionReminders() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("style-mcp-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: root) }
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)

        let libDir = root.appendingPathComponent("library-styles")
        let projA = root.appendingPathComponent("A.arclight")
        let projB = root.appendingPathComponent("B.arclight")
        let storeA = try ProjectStore.create(at: projA, name: "A")
        let storeB = try ProjectStore.create(at: projB, name: "B")
        try samplePNGBytes().write(to: storeA.assetsURL.appendingPathComponent("ink-plate.png"))

        var scene = Scene(id: "intro", duration: 3)
        scene.nodes = [Node(id: "bg", type: "image", props: ["src": .value("ink-plate.png")])]
        try storeA.save(scene: scene)

        try StyleLibrary.withOverrideLibraryDir(libDir) {
            let serverA = MCPServer(projectPath: storeA.url.path, chat: true)
            func run(_ srv: MCPServer, _ name: String, _ args: [String: JSONValue] = [:]) throws -> String {
                let tool = try #require(srv.tools.first { $0.name == name })
                return try tool.run(args).compactMap { $0.object?["text"]?.string }.joined(separator: "\n")
            }

            let setOut = try run(
                serverA, "style_set",
                [
                    "name": "Noir Etching",
                    "medium": "Drypoint hatching",
                    "add_avoid": ["flat clipart", "neon"],
                    "add_reference": "ink-plate.png",
                    "save_to_library": true,
                ])
            #expect(setOut.contains("saved project style & global preset"))
            #expect(try run(serverA, "style_get").contains("Drypoint hatching"))
            #expect(try run(serverA, "project_get").contains("style: Noir Etching (1 ref(s))"))
            #expect(try run(serverA, "scene_get", ["scene": "intro"]).contains("render_frames"))

            let serverB = MCPServer(projectPath: storeB.url.path, chat: true)
            let newProject = try run(serverB, "style_get")
            #expect(!newProject.contains("noir-etching") && !newProject.contains("Drypoint hatching"))
            #expect(ChatPrompt.styleNote(nil, project: storeB.url) == nil)
            #expect(try run(serverB, "style_presets").contains("noir-etching"))
            let applyOut = try run(serverB, "style_apply", ["style": "noir-etching"])
            #expect(applyOut.contains("imported refs: ink-plate.png"))
            #expect(
                try run(serverB, "guide", ["topic": "art_direction", "treatment": "A pitch"]) == ArtDirection.guide)

            let note = try #require(
                ChatPrompt.styleNote(
                    StyleLibrary.readProject(storeB.url), project: storeB.url, library: StyleLibrary.all()))
            #expect(note.contains("<visual_style>") && note.contains("Drypoint hatching"))

            let emptyProjectNote = try #require(
                ChatPrompt.styleNote(nil, project: root, library: StyleLibrary.all()))
            #expect(emptyProjectNote.contains("noir-etching") && emptyProjectNote.contains("style_apply"))
            #expect(!emptyProjectNote.contains("<visual_style>"))

            let scenesNote = try #require(ChatPrompt.projectScenesNote(["intro", "crime"]))
            #expect(scenesNote.contains("render_frames") && scenesNote.contains("intro"))

            let delOut = try run(serverB, "style_delete", ["style": "noir-etching"])
            #expect(delOut.contains("deleted global style"))
            #expect(StyleLibrary.all().isEmpty)
        }
    }
}
