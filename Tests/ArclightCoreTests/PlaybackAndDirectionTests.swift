import ArclightPrompts
import Foundation
import Testing

@testable import ArclightCore
@testable import ArclightEditor
@testable import ArclightMCP

@Suite(.serialized) struct PlaybackAndDirectionTests {
    @Test @MainActor func newChatDecidesUnlessConfiguredAndKeepsExplicitMode() throws {
        let box = try TempProject()
        defer { box.remove() }
        try ChatSettings.withOverrideURL(box.url.appendingPathComponent("settings.json")) {
            let chat = ChatController(project: box.url)
            #expect(chat.firstCut)
            #expect(!chat.firstCutPermissions.audioReview && !chat.firstCutPermissions.generatedImages)
            chat.firstCut = false
            let data = try JSONEncoder().encode(chat.transcript)
            let saved = try JSONDecoder().decode(ChatTranscript.self, from: data)
            #expect(!ChatController(project: box.url, transcript: saved).firstCut)
            var prior = ChatTranscript()
            prior.items.append(ChatItem(kind: .user, text: "old conversation"))
            #expect(!ChatController(project: box.url, transcript: prior).firstCut)
            ChatSettings.directionStages = [.look]
            #expect(!ChatController(project: box.url).firstCut)
            ChatSettings.directionStages = []
            #expect(ChatController(project: box.url).firstCut)
        }
    }

    @Test func gradientKeepsItsTranslucentAndTransparentStops() throws {
        let gradient: JSONValue = [
            "linear": [0, 0, 0, 300], "stops": [[0, "#142033"], [0.5, "#142033@72"], [1, "#142033@0"]],
        ]
        let fill = try #require(GradientFill(gradient, opacity: 1))
        #expect(fill.info.y == 3)
        #expect(fill.colors[1].w == 0.72)
        #expect(fill.colors[2].w == 0)
        #expect(RGBA.parse("#fff@110") == nil)
        #expect(RGBA.parse("#fff@12@20") == nil)
    }

    @Test func pageIsExplicitAndNeverInterpretedAsAFile() throws {
        for url in [
            "file:///etc/hosts", "http://example.org", "https://127.0.0.1", "https://[::1]",
            "https://example.org@localhost", "https://a.test:88/", "https://a.local/", "https://x.org\\@a.test/",
        ] {
            #expect(throws: ToolError.self) { try PublicPage(url) }
        }
        for ip: UInt32 in [
            0x0a000001, 0x7f000001, 0x64400001, 0xc0a80001, 0xa9fe0102, 0xac100002, 0xc6120001, 0xe0010203,
        ] {
            #expect(!PublicPage.allowed(ip))
        }
        #expect(PublicPage.allowed(0x08080808))
        #expect(try PublicPage("https://example.org/a#x").url == "https://example.org/a")
        #expect(
            PublicPage.extract(
                "<head><style>body{}</style></head><script>ignored</script><svg>no</svg><p>One &amp; two</p>")
                == "One & two")
        let box = try TempProject()
        defer { box.remove() }
        let server = MCPServer(projectPath: box.url.path, chat: true)
        #expect(throws: ToolError.self) { try server.pageTool().run(["url": "https://example.org"]) }
    }

    @Test func includedMusicIsLocalAndImportable() async throws {
        let box = try TempProject()
        defer { box.remove() }
        let lib = SoundLibrary()
        let list = try await lib.search("", kind: .music, source: .local)
        #expect(list.count == Music.allCases.count)
        #expect(try await lib.search("funk", kind: .music, source: .local).map(\.id) == ["music-stride"])
        #expect(try await lib.search("", kind: .music, maxSeconds: 20, source: .local).isEmpty)
        for track in list {
            let saved = try await lib.importSound(track.id, store: box.store)
            let file = box.store.assetsURL.appendingPathComponent(saved.asset)
            let expected = try #require(track.duration)
            let info = try #require(SceneAudio.info(file))
            #expect(abs(info.duration - expected) < 0.1)
            #expect(!track.licenseName.contains("CC"))
        }
        await #expect(throws: (any Error).self) { try await lib.get("music-../../unknown") }
    }

    @Test func effectPlacementFollowsOverlappingMusicAndInvalidatesOnGainEdit() throws {
        let box = try TempProject()
        defer { box.remove() }
        let assets = box.store.assetsURL
        var bed = AudioRef(src: try box.store.importAsset(from: Music.fold.asset))
        bed.role = "music"
        bed.offset = 2
        bed.gain = 0.5
        var scene = Scene(id: "edit", duration: 10)
        scene.sounds = [bed]
        let server = MCPServer(projectPath: box.url.path)
        let first = try #require(server.musicBaseline(in: scene, assets: assets, range: 120000..<160000))
        #expect(first < -16)
        #expect(server.musicBaseline(in: scene, assets: assets, range: 0..<48000) == nil)
        scene.sounds?[0].gain = 0.25
        let quieter = try #require(server.musicBaseline(in: scene, assets: assets, range: 120000..<160000))
        #expect(abs(first - quieter - 6.02) < 0.1)
        scene.sounds?[0].mute = true
        #expect(server.musicBaseline(in: scene, assets: assets, range: 120000..<160000) == nil)
    }

    @Test func monitorUsesTheExportMixAndInvalidatesOnlyForSound() throws {
        let box = try TempProject()
        defer { box.remove() }
        let assets = box.store.assetsURL
        let source = try #require(Foley.recordings.first)
        let asset = try box.store.importAsset(from: source.asset)
        var scene = Scene(id: "dense", duration: 2)
        scene.sounds = (0..<125).map { i in
            var ref = AudioRef(src: asset)
            ref.id = "hit-\(i)"
            ref.offset = 0.013 * Double(i)
            ref.gain = 0.22
            ref.length = 0.12
            ref.fadeIn = 0.004
            ref.pan = i.isMultiple(of: 2) ? 0.5 : -0.35
            return ref
        }
        scene.sounds?[0].mute = true
        let input = AudioPlayback.Input(scene, solo: nil, assets: assets)
        scene.name = "visual change"
        #expect(input == AudioPlayback.Input(scene, solo: nil, assets: assets))
        #expect(input.scene.audibleClips.count == 124)
        #expect(!MCPServer.repetitionNotes(input.scene.audibleClips).isEmpty)
        let solo = AudioPlayback.Input(scene, solo: "hit-0", assets: assets)
        #expect(solo.scene.audibleClips.map(\.id) == ["hit-0"])
        let expected = try #require(
            try ProjectSound.exportMix(
                scenes: [scene], counts: [60], fps: 30, project: box.store.project, assets: assets))
        let actual = try input.render(assets: assets)
        let wav = try Stereo.read(actual.file.url)
        #expect(wav.count == expected.count)
        #expect(expected.peak > 0)
        #expect(zip(wav.l, expected.l).allSatisfy { abs($0 - $1) < 0.000001 })
        #expect(zip(wav.r, expected.r).allSatisfy { abs($0 - $1) < 0.000001 })
        scene.sounds?[3].gain = 0.1
        #expect(input != AudioPlayback.Input(scene, solo: nil, assets: assets))
        scene.loudness = -19
        #expect(input != AudioPlayback.Input(scene, solo: nil, assets: assets))
    }

    @Test func numberedExportSupersedesAnOlderMovie() throws {
        let box = try TempProject(scenes: [Scene(id: "scene-1")])
        defer { box.remove() }
        let folder = box.url.appendingPathComponent("exports")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        func stale() -> String? { ExportFreshness.outdated(in: folder, store: box.store, active: "scene-1") }
        #expect(stale() == nil)
        let before = folder.appendingPathComponent("scene-1.mp4")
        try Data().write(to: before)
        try FileManager.default.setAttributes(
            [.modificationDate: Date(timeIntervalSinceNow: -40)], ofItemAtPath: before.path)
        #expect(stale() == "scene-1.mp4")
        try Data().write(to: folder.appendingPathComponent("scene-1-2.mp4"))
        #expect(stale() == nil)
    }
}
