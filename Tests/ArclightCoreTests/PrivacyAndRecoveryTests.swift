import Foundation
import Testing
import os

@testable import ArclightCore
@testable import ArclightEditor
@testable import ArclightMCP

struct PrivacyAndRecoveryTests {
    let fm = FileManager.default

    @Test func cleanProjectKeepsMutedAndActiveSoundtrackAndMixesOffline() throws {
        let box = try TempProject(scenes: [Scene(id: "intro", duration: 3)])
        let dest = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".arclight")
        defer { box.remove(); try? fm.removeItem(at: dest) }
        var project = box.store.project
        var music = AudioRef(src: "music.wav")
        music.role = "music"
        var muted = AudioRef(src: "alternate.wav")
        muted.role = "music"
        muted.mute = true
        project.soundtrack = [music, muted]
        try box.store.update(project: project)
        for track in [music, muted] {
            try tone(box.store.assetsURL.appendingPathComponent(track.src), seconds: 0.2)
        }
        var inventory = MediaInventory()
        inventory.add(project)
        #expect(inventory.used.isSuperset(of: ["music.wav", "alternate.wav"]))
        let plan = try CleanProject(project: box.url)
        #expect(plan.files == ["assets/alternate.wav", "assets/music.wav", "project.json", "scenes/intro.json"])
        try plan.write(to: dest)
        box.remove()
        let copy = try ProjectStore(url: dest)
        #expect(Doctor.check(copy).isEmpty)
        let mix = try ProjectSound.checkedMix(
            scenes: copy.orderedScenes, counts: [90], fps: 30, project: copy.project, assets: copy.assetsURL)
        #expect(mix?.l.contains { abs($0) > 0.01 } == true)
    }

    @Test func missingOrUnreadableSoundtracksStopSharing() throws {
        let box = try TempProject(scenes: [Scene(id: "intro", duration: 3)])
        let dest = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".arclight")
        defer { box.remove(); try? fm.removeItem(at: dest) }
        var project = box.store.project
        var music = AudioRef(src: "music.wav")
        music.role = "music"
        project.soundtrack = [music]
        try box.store.update(project: project)
        #expect(Doctor.check(box.store).contains { $0.severity == .error && $0.message.contains(music.src) })
        #expect(throws: ModelError.self) { try CleanProject(project: box.url) }
        try Data([0, 1]).write(to: box.store.assetsURL.appendingPathComponent(music.src))
        #expect(Doctor.check(box.store).contains { $0.severity == .error && $0.message.contains(music.src) })
        let plan = try CleanProject(project: box.url)
        #expect(throws: ModelError.self) { try plan.write(to: dest) }
        #expect(!fm.fileExists(atPath: dest.path))
    }

    @Test func cleanCopyFollowsMediaFieldsAndSkipsUnrelatedThemeStrings() throws {
        var scene = Scene(id: "intro", duration: 3)
        scene.theme = ["hero": "photo.png", "unrelated": "private.png"]
        scene.nodes = [
            Node(id: "pic", type: "image", props: ["src": .value("$hero"), "depth": .value("depth.png")]),
            Node(id: "box", type: "box", props: ["front": .value(["src": "face.png"])]),
            Node(id: "rep", type: "repeater", props: ["items": .value([["src": "item.png"]])]),
        ]
        let box = try TempProject(scenes: [scene])
        defer { box.remove() }
        var project = box.store.project
        var es = LanguageVariant()
        es.images["photo.png"] = "foto.png"
        project.languages["es"] = es
        try box.store.update(project: project)
        for name in ["photo.png", "depth.png", "face.png", "item.png", "foto.png", "private.png"] {
            try Data([1]).write(to: box.store.assetsURL.appendingPathComponent(name))
        }
        let plan = try CleanProject(project: box.url)
        #expect(
            plan.files.filter { $0.hasPrefix("assets/") } == [
                "assets/depth.png", "assets/face.png", "assets/foto.png", "assets/item.png", "assets/photo.png",
            ])
        try fm.removeItem(at: box.store.assetsURL.appendingPathComponent("depth.png"))
        #expect(throws: ModelError.self) { try CleanProject(project: box.url) }
    }

    @Test func shareOnlyReviewedFiles() throws {
        var scene = Scene(id: "intro", duration: 3)
        scene.nodes = [
            Node(id: "pic", type: "image", props: ["src": .value("hero.png")]),
            Node(id: "caption", type: "text", props: ["text": .value("private.png")]),
        ]
        var draft = Scene(id: "draft", duration: 2)
        draft.draft = true
        let box = try TempProject(scenes: [scene, draft])
        let dest = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".arclight")
        defer { box.remove(); try? fm.removeItem(at: dest) }
        for name in ["hero.png", "private.png"] {
            try Data([1]).write(to: box.store.assetsURL.appendingPathComponent(name))
        }
        var t = ChatTranscript()
        t.items = [ChatItem(kind: .user, text: "personal")]
        try t.save(project: box.url)
        try Data([2]).write(to: box.url.appendingPathComponent("notes.txt"))
        let plan = try CleanProject(project: box.url)
        #expect(plan.files == ["assets/hero.png", "project.json", "scenes/intro.json"])
        try plan.write(to: dest)
        #expect(try ProjectStore(url: dest).scene("intro").rev == 0)
        #expect(!fm.fileExists(atPath: dest.appendingPathComponent(".arclight").path))
        #expect(!fm.fileExists(atPath: dest.appendingPathComponent(".history").path))
        #expect(throws: (any Error).self) { try plan.write(to: dest) }
        #expect(try Data(contentsOf: dest.appendingPathComponent("assets/hero.png")) == Data([1]))
        #expect(ChatTranscript.load(t.id, project: box.url) != nil)
    }

    @Test func changedProjectAndLinkedMediaRefuseExport() throws {
        let box = try TempProject(scenes: [Scene(id: "s", duration: 4)])
        defer { box.remove() }
        let plan = try CleanProject(project: box.url)
        var scene = try box.store.scene("s")
        scene.nodes = [Node(id: "i", type: "image", props: ["src": .value("link.png")])]
        try box.store.save(scene: scene)
        let dest = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".arclight")
        #expect(throws: ModelError.self) { try plan.write(to: dest) }
        #expect(!fm.fileExists(atPath: dest.path))
        try fm.createSymbolicLink(
            at: box.store.assetsURL.appendingPathComponent("link.png"),
            withDestinationURL: box.url.appendingPathComponent("project.json"))
        #expect(throws: ModelError.self) { try CleanProject(project: box.url) }
    }

    @Test func failedChatSavesRetainLatestVersion() throws {
        let box = try TempProject()
        defer { box.remove() }
        let hidden = box.url.appendingPathComponent(".arclight")
        try Data().write(to: hidden)
        let chat = ChatController(project: box.url)
        chat.transcript.items = [ChatItem(kind: .user, text: "first")]
        chat.persist()
        #expect(!chat.persistence.retryAndFlush())
        chat.transcript.items.append(ChatItem(kind: .user, text: "second"))
        chat.persist()
        #expect(!chat.persistence.retryAndFlush())
        try fm.removeItem(at: hidden)
        #expect(chat.persistence.retryAndFlush())
        #expect(ChatTranscript.load(chat.id, project: box.url)?.items.map(\.text) == ["first", "second"])
    }

    @Test func unreadableTranscriptCannotBeOverwrittenByNewMessages() throws {
        let box = try TempProject()
        defer { box.remove() }
        var t = ChatTranscript()
        t.items = [ChatItem(kind: .user, text: "original")]
        try t.save(project: box.url)
        var index = ChatIndex()
        index.note(t.summary)
        try index.save(project: box.url)
        let file = ChatTranscript.file(t.id, project: box.url)
        let damaged = Data("{".utf8)
        try damaged.write(to: file)
        let store = ChatStore(project: box.url)
        #expect(store.active.id != t.id)
        store.active.transcript.items.append(ChatItem(kind: .user, text: "new"))
        store.active.persist()
        #expect(store.persistence.retryAndFlush())
        #expect(try Data(contentsOf: file) == damaged)
    }

    @Test func modelChangesKeepApprovalChecks() throws {
        let box = try TempProject()
        defer { box.remove() }
        let server = MCPServer(projectPath: box.url.path)
        let provider = try server.authorized(FalProvider(key: "test"), operation: "model_generate")
        let changed = provider.generating(with: "image").modelling(with: "3d")
        #expect(throws: ToolError.self) { try changed.authorizeSubmission?("image") }
        #expect(throws: ToolError.self) { try changed.authorizeSubmission?("3d") }
    }

    @Test func permissionsArePerCallAndFailClosed() throws {
        let box = try TempProject(scenes: [Scene(id: "s", duration: 2)])
        defer { box.remove() }
        let external = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".png")
        try Data([1]).write(to: external)
        defer { try? fm.removeItem(at: external) }
        let server = MCPServer(projectPath: box.url.path)
        #expect(throws: ToolError.self) {
            try server.authorized(FalProvider(key: "test"), operation: "audio_transcribe").authorizeSubmission?(
                "scribe")
        }
        let tool = try #require(server.tools.first { $0.name == "asset_import" })
        let args: [String: JSONValue] = ["path": .string(external.path), "confirm_paid": true]
        #expect(throws: ToolError.self) { try tool.run(args) }
        #expect(throws: ToolError.self) { try server.outputURL(external.path, in: box.store) }
        let delete = try #require(server.tools.first { $0.name == "scene_delete" })
        #expect(throws: ToolError.self) { try delete.run(["scene": "s"]) }
        let decisions = OSAllocatedUnfairLock(initialState: [AuthorizationPolicy.Request]())
        server.authorization.approve = { request in
            decisions.withLock {
                $0.append(request); return $0.count == 1 && request.capability == .read
            }
        }
        _ = try tool.run(args)
        #expect(throws: ToolError.self) { try tool.run(args) }
        #expect(decisions.withLock { $0.count } == 2)
        #expect(try ProjectStore(url: box.url).scene("s").duration == 2)
    }

    @Test func activityRefreshDoesNotDuplicateEntries() throws {
        let box = try TempProject()
        defer { box.remove() }
        let monitor = ActivityMonitor()
        let entry = ActivityEntry(source: .editor, tool: "edit", summary: "ok", write: true)
        ActivityLog.append(entry, project: box.url)
        monitor.refresh(project: box.url)
        monitor.refresh(project: box.url, force: true)
        #expect(monitor.entries == [entry])
    }
}
