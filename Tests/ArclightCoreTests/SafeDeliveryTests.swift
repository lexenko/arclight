import AppKit
import Foundation
import Testing

@testable import ArclightCore
@testable import ArclightEditor

@Suite(.serialized) struct SafeDeliveryTests {
    private let project = Project(name: "Demo", size: [320, 180])
    private let scene = Scene(id: "shot.v1", duration: 0.52)

    @Test func publicationIsExclusiveEvenAfterPreflight() throws {
        let p = try TempProject()
        defer { p.remove() }
        let file = p.url.appendingPathComponent("final.v1.mp4")
        let first = try ExportDestination(file, policy: .fail)
        defer { first.cleanup() }
        let second = try ExportDestination(file, policy: .fail)
        defer { second.cleanup() }
        let third = try ExportDestination(file, policy: .keepBoth)
        defer { third.cleanup() }
        try Data([1]).write(to: first.staged)
        try Data([2]).write(to: second.staged)
        try Data([3]).write(to: third.staged)
        _ = try first.publish()
        #expect(throws: (any Error).self) { try second.publish() }
        let copy = try third.publish()
        #expect(copy.lastPathComponent == "final.v1-2.mp4")
        #expect(try Data(contentsOf: file) == Data([1]))
        #expect(try Data(contentsOf: copy) == Data([3]))
    }

    @Test(.requiresMetal) func cancelledAtLastFrameNeverPublishes() throws {
        let p = try TempProject()
        defer { p.remove() }
        let ex = Exporter(renderer: try Renderer(), collisionPolicy: .keepBoth)
        let folder = p.url.appendingPathComponent("exports")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let master = folder.appendingPathComponent("final.mp4")
        try Data([7]).write(to: master)
        for format in [ExportFormat.mp4, .png] {
            var options = ExportOptions()
            options.format = format
            var stop = false
            ex.isCancelled = { stop }
            let path = folder.appendingPathComponent("final." + format.ext)
            #expect(throws: CancellationError.self) {
                try ex.export(scene: scene, project: project, assets: p.store.assetsURL, to: path, options: options) {
                    frame, total in stop = frame == total
                }
            }
            #expect(try FileManager.default.contentsOfDirectory(atPath: folder.path) == ["final.mp4"])
            #expect(try Data(contentsOf: master) == Data([7]))
        }
    }

    @Test(.requiresMetal) func sequencesPreserveDotsAndUnrelatedFiles() throws {
        let p = try TempProject()
        defer { p.remove() }
        let fm = FileManager.default
        let foreign = p.url.appendingPathComponent("shot_png/keep.txt")
        try fm.createDirectory(at: foreign.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data([1]).write(to: foreign)
        var o = ExportOptions()
        o.format = .png
        let ex = Exporter(renderer: try Renderer(), collisionPolicy: .keepBoth)
        for (name, expected) in [("shot.v1", "shot.v1_png"), ("shot.v2", "shot.v2_png"), ("shot.v1", "shot.v1_png-2")] {
            let r = try ex.export(
                scene: Scene(id: name, duration: 0.52), project: project, assets: nil,
                to: p.url.appendingPathComponent(name + ".png"), options: o)
            #expect(r.url.lastPathComponent == expected)
            let names = try fm.contentsOfDirectory(atPath: r.url.path)
            #expect(names.count == 16)
            #expect(names.allSatisfy { $0.hasPrefix(name + "_") })
        }
        #expect(try Data(contentsOf: foreign) == Data([1]))
    }

    @Test(.requiresMetal) func failedMixDoesNotLeaveSilentMovieOrReplacePriorMaster() throws {
        let p = try TempProject()
        defer { p.remove() }
        let master = p.url.appendingPathComponent("master.mp4")
        try Data([8, 9]).write(to: master)
        let ex = Exporter(renderer: try Renderer(), collisionPolicy: .keepBoth)
        var broken = scene
        broken.audio = AudioRef(src: "missing-voice.wav")
        var joined = project
        joined.soundTail = 0.1
        for masterMode in [false, true] {
            do {
                if masterMode {
                    _ = try ex.export(
                        scenes: [broken], project: joined, assets: p.store.assetsURL, to: master, options: .init())
                } else {
                    _ = try ex.export(
                        scene: broken, project: joined, assets: p.store.assetsURL, to: master, options: .init())
                }
                Issue.record("Export omitted a required stem")
            } catch {
                #expect(String(describing: error).contains("missing-voice.wav"))
            }
            #expect(try Data(contentsOf: master) == Data([8, 9]))
            #expect(!FileManager.default.fileExists(atPath: p.url.appendingPathComponent("master-2.mp4").path))
        }
        broken.audio?.mute = true
        let result = try ex.export(
            scene: broken, project: project, assets: p.store.assetsURL, to: master, options: .init())
        #expect(result.url.lastPathComponent == "master-2.mp4")
    }

    @Test func missingRecordsCannotDisappearFromAnExportOrRename() throws {
        let p = try TempProject(scenes: [scene, Scene(id: "b", duration: 1)])
        defer { p.remove() }
        let order = p.store.orderedScenes
        let index = p.url.appendingPathComponent("project.json")
        let original = try Data(contentsOf: index)
        let file = p.url.appendingPathComponent("scenes/b.json")
        let bytes = try Data(contentsOf: file)
        try FileManager.default.removeItem(at: file)
        #expect(throws: (any Error).self) { try p.store.reload() }
        #expect(throws: (any Error).self) {
            try ExportJob.verifySnapshot(at: p.url, project: p.store.project, scenes: order, all: true)
        }
        #expect(try Data(contentsOf: index) == original)
        #expect(p.store.orderedScenes == order)
        var renamed = p.store.project
        renamed.name = "Renamed"
        try p.store.update(project: renamed)
        #expect(try JSONDecoder().decode(Project.self, from: Data(contentsOf: index)).scenes == ["shot.v1", "b"])
        try bytes.write(to: file)
        try ExportJob.verifySnapshot(at: p.url, project: renamed, scenes: order, all: true)
        #expect(throws: (any Error).self) {
            try ExportJob.verifySnapshot(at: p.url, project: renamed, scenes: [order[0]], all: true)
        }
    }

    @Test func progressIsNotCompletion() {
        let job = ExportJob()
        #expect(job.start())
        job.progress = 1
        job.results = [URL(fileURLWithPath: "/completed.mp4")]
        job.cancel()
        #expect(job.running)
        #expect(!job.start())
        #expect(job.isCancelled())
        job.finish(error: "Cancelled")
        #expect(!job.running && job.results.count == 1)
        #expect(job.start())
        #expect(job.results.isEmpty && !job.isCancelled())
    }

    @Test func layoutChecksUseTheRenderedLanguage() {
        var localized = project
        var variant = LanguageVariant()
        variant.text["Start"] = "Starten Sie Ihre kostenlose Testversion noch heute"
        localized.languages["de"] = variant
        localized.language = "de"
        var title = scene
        title.nodes = [
            Node(
                id: "cta", type: "text",
                props: [
                    "text": .value("Start"), "x": .value(20), "y": .value(85), "size": .value(32),
                    "font": .value("Helvetica"),
                ])
        ]
        func clipped(_ p: Project) -> Bool {
            SceneCritic.analyze(title, project: p).contains { $0.node == "cta" && $0.message.contains("clipped") }
        }
        #expect(!clipped(project))
        #expect(clipped(localized))
    }

    @Test(.requiresMetal) func unsupportedCutAndStaleKeysNeverDeleteTheUnderlyingLayer() throws {
        var s = EditorDocumentTests.scene
        s.audio = AudioRef(src: "audio.wav")
        let (doc, p) = try makeDoc(scene: s)
        defer { p.remove() }
        let original = doc.scene
        doc.selectedSound = EditorDocument.sceneAudioId
        doc.cutSelection()
        #expect(doc.scene == original)
        doc.selection = "title"
        doc.timelineUI.focused = true
        doc.timelineUI.selectedKeys = [KeyRef(node: "title", prop: "opacity", t: 0)]
        doc.cutSelection()
        #expect(doc.scene == original)
        doc.timelineUI.selectedKeys = [KeyRef(node: "gone", prop: "opacity", t: 0)]
        if !doc.deleteSelectedKeys() { doc.deleteSelection() }
        #expect(doc.scene == original)
    }
    @Test(.requiresMetal) func menuShortcutsCannotTrimOrDisableTheLayer() throws {
        let (doc, p) = try makeDoc(scene: EditorDocumentTests.scene)
        defer { p.remove() }
        doc.selection = "title"
        doc.time = 0.5
        let initial = doc.scene
        for (key, code) in [("i", 34), ("o", 31), ("d", 2)] {
            let event = try #require(
                NSEvent.keyEvent(
                    with: .keyDown, location: .zero, modifierFlags: [.command, .option], timestamp: 0, windowNumber: 0,
                    context: nil, characters: key, charactersIgnoringModifiers: key, isARepeat: false,
                    keyCode: UInt16(code)))
            let result = KeyCommands.routeEditorKey(event, doc: doc) { _ in Issue.record("Unexpected cinema toggle") }
            #expect(result === event)
            #expect(doc.scene == initial)
            #expect(doc.saveNow() == .unchanged)
        }
    }
    @Test func visualPreflightUsesSelectedLanguageAndSceneTheme() throws {
        let p = try TempProject()
        defer { p.remove() }
        var localized = project
        var variant = LanguageVariant()
        variant.images["original.png"] = "translated.png"
        localized.languages["de"] = variant
        localized.language = "de"
        var s = scene
        s.theme = ["hero": "original.png"]
        s.nodes = [Node(id: "hero", type: "image", props: ["src": .value("$hero")])]
        let expr = ExprEngine()
        #expect(throws: ModelError.self) {
            try MediaInventory.checkVisualInputs(s, project: localized, assets: p.store.assetsURL, expr: expr)
        }
        try Data([1]).write(to: p.store.assetsURL.appendingPathComponent("translated.png"))
        try MediaInventory.checkVisualInputs(s, project: localized, assets: p.store.assetsURL, expr: expr)
        #expect(throws: ModelError.self) {
            try MediaInventory.checkVisualInputs(s, project: project, assets: p.store.assetsURL, expr: expr)
        }
    }
}
