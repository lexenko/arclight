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

    @Test func seriesTypographyUsesLayerOverridesWithoutCopyingScripts() throws {
        let evaluator = Evaluator()
        var scene = Scene(id: "test", duration: 2)
        scene.nodes = [
            Node(
                id: "private", type: "text",
                props: [
                    "text": .value("confidential"), "font": .value("Avenir-Black"),
                    "size": .value(96), "tracking": .value(2), "color": .value("#FFBB55"),
                ]),
            Node(id: "hidden", type: "text", props: ["opacity": .value(0), "font": .value("HiddenFont")]),
        ]
        let sample = try #require(
            StyleProfile.typography(
                evaluator.evaluate(scene, T: 0),
                evaluator: evaluator, canvas: (1920, 1080)))
        #expect(sample.contains("Avenir-Black") && sample.contains("96.0") && sample.contains("2.0"))
        #expect(!sample.contains("confidential") && !sample.contains("private") && !sample.contains("HiddenFont"))
    }

    @Test func seriesFrameTravelsWithoutOriginalProjectOrLibrary() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        try StyleLibrary.withOverrideLibraryDir(root.appendingPathComponent("library")) {
            let source = try ProjectStore.create(at: root.appendingPathComponent("source.arclight"), name: "Original")
            var project = source.project
            project.theme["accent"] = "#A43C25"
            try source.update(project: project)
            let frame = try #require(ImageData.context(16, 16)?.makeImage())
            let style = try StyleLibrary.saveSeries(
                StyleProfile(motion: "Held frames"), named: "Мой канал",
                from: source, frame: frame)
            #expect(StyleLibrary.readProject(source.url) == nil)
            #expect(throws: ModelError.self) {
                try StyleLibrary.saveSeries(StyleProfile(), named: "мой канал", from: source, frame: nil)
            }
            #expect(StyleLibrary.all().count == 1)
            try FileManager.default.removeItem(at: source.url)
            let copy = try LibraryModel.createProject(
                in: root, name: "Ep 2", size: (1080, 1920), fps: 24,
                template: nil, styleID: style.id)
            try StyleLibrary.deleteFromLibrary(style.id)
            let store = try ProjectStore(url: copy)
            #expect(store.project.theme["accent"] == "#A43C25")
            #expect(store.project.size == [1080, 1920])
            #expect(store.project.fps == 24)
            #expect(store.orderedScenes.count == 1)
            #expect(store.orderedScenes[0].nodes.isEmpty)
            let applied = try #require(StyleLibrary.readProject(copy))
            let name = try #require(applied.references.first)
            #expect(try Data(contentsOf: store.assetsURL.appendingPathComponent(name)).count > 0)
            let note = try #require(ChatPrompt.styleNote(applied, project: copy))
            #expect(note.contains(name) && note.contains("Held frames") && !note.contains("source.arclight"))
            #expect(ChatEditorNote(text: "", hasArtwork: false, blankMotionProject: true).hasEstablishedLook(applied))
            let blank = try LibraryModel.createProject(
                in: root, name: "Other", size: (720, 720), fps: 25, template: nil)
            #expect(StyleLibrary.readProject(blank) == nil)
            #expect(try ProjectStore(url: blank).project.theme == Project.defaultTheme)
        }
    }

    @Test func applyingStyleProtectsExistingAssetsAndRejectsMissingReferences() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        try StyleLibrary.withOverrideLibraryDir(root.appendingPathComponent("library")) {
            let a = try ProjectStore.create(at: root.appendingPathComponent("A.arclight"), name: "A")
            let b = try ProjectStore.create(at: root.appendingPathComponent("B.arclight"), name: "B")
            let style = StyleProfile(references: ["Свет и тень.png"])
            #expect(throws: ModelError.self) { try StyleLibrary.saveSeries(style, named: "ABC", from: a, frame: nil) }
            #expect(StyleLibrary.all().isEmpty)
            let image = samplePNGBytes()
            try image.write(to: a.assetsURL.appendingPathComponent("Свет и тень.png"))
            let existing = b.assetsURL.appendingPathComponent("Свет и тень.png")
            try Data([42]).write(to: existing)
            let saved = try StyleLibrary.saveSeries(style, named: "ABC", from: a, frame: nil)
            let copy = try StyleLibrary.applyToProject(saved.id, store: b)
            let file = try #require(copy.style.references.first)
            #expect(try Data(contentsOf: existing) == Data([42]))
            #expect(try Data(contentsOf: b.assetsURL.appendingPathComponent(file)) == image)
            let repeated = try StyleLibrary.applyToProject(saved.id, store: b)
            #expect(repeated.style.references == [file])
            #expect(repeated.style.promptBlock(projectAssetsURL: b.assetsURL).contains(file))
            try FileManager.default.removeItem(at: StyleLibrary.referenceDir(for: saved.id))
            #expect(throws: ModelError.self) {
                try LibraryModel.createProject(
                    in: root, name: "Missing", size: (720, 720), fps: 25,
                    template: nil, styleID: saved.id)
            }
            #expect(!FileManager.default.fileExists(atPath: root.appendingPathComponent("Missing.arclight").path))
        }
    }
}
