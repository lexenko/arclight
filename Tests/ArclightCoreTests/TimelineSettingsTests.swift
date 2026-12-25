import Foundation
import Testing

@testable import ArclightCore
@testable import ArclightMCP

struct TimelineSettingsTests {
    @Test func compatibilityAndTrackUpdates() throws {
        let legacy = try JSONDecoder().decode(Project.self, from: Data("{}".utf8))
        #expect(legacy.soundtrack == nil && legacy.soundTail == nil)
        let p = try TempProject()
        defer { p.remove() }
        let file = p.store.assetsURL.appendingPathComponent("music.wav")
        try FileManager.default.createDirectory(at: p.store.assetsURL, withIntermediateDirectories: true)
        try AudioFiles.writeWAV([Float](repeating: 0, count: 1000), sampleRate: 48000, to: file)
        let server = MCPServer(projectPath: p.url.path)
        let update = try #require(server.tools.first { $0.name == "project_update" })
        let args: [String: JSONValue] = [
            "audioDirection": ["externalVoice": true, "mode": "spots"], "soundTail": 0.5,
            "soundtrack": [
                [
                    "src": "music.wav", "role": "music", "eq": [-1, 0, 2], "width": 1.2,
                    "automation": [[0, 0], [1, 1]],
                ]
            ],
        ]
        _ = try update.run(args)
        let stored = try ProjectStore(url: p.url).project
        #expect(stored.audioDirection?.externalVoice == true && stored.soundTail == 0.5)
        #expect(stored.soundtrack?.first?.automation == [[0, 0], [1, 1]])
        for bad: JSONValue in [
            ["src": "music.wav", "role": "music", "eq": [0]],
            ["src": "music.wav", "role": "music", "automation": [[1, 2], [0, 1]]],
            ["src": "../secret", "role": "voice"], ["src": "music.wav", "role": "invalid"],
            ["src": "absent.wav", "role": "sfx"],
        ] {
            #expect(throws: (any Error).self) { try update.run(["soundtrack": .array([bad])]) }
        }
        #expect(try ProjectStore(url: p.url).project == stored)
        _ = try update.run(["soundtrack": []])
        #expect(try ProjectStore(url: p.url).project.soundTail == nil)
    }

    @Test func editorContextTracksChangesAndRemovals() {
        func context(_ note: String?, _ time: String) -> TurnContext {
            TurnContext(
                editorNote:
                    "time=\(time)\n<scene_continuity>shot</scene_continuity>\n<project_script>body</project_script>",
                projectNotes: note, style: nil, sound: nil, direction: "off")
        }
        let one = context("rule", "1")
        let two = context("rule", "2")
        #expect(one.prompt(after: nil).contains("body"))
        #expect(two.prompt(after: one) == "time=2")
        #expect(context(nil, "3").prompt(after: two).contains("Cleared"))
        #expect(two.prompt(after: nil).contains("rule"))
    }
}

extension TimelineSettingsTests {
    @Test func approvalIsOneShot() async throws {
        let project = try TempProject()
        defer { project.remove() }
        let listener = try #require(
            EditorApproval(project: project.url) { card, respond in
                respond(card.detail == "yes")
                respond(true)
            })
        defer { withExtendedLifetime(listener) {} }
        let results = await Task.detached {
            ["yes", "no"].map { EditorApproval.ask(project: project.url, title: "test", detail: $0) }
        }.value
        #expect(results == [true, false])
    }
}

extension TimelineSettingsTests {
    @Test(.requiresMetal) func joinedMovieContainsTheMasteredBedAndTail() async throws {
        try await offPool {
            let project = try TempProject("joined-audio")
            defer { project.remove() }
            let assets = project.store.assetsURL
            try FileManager.default.createDirectory(at: assets, withIntermediateDirectories: true)
            let source = assets.appendingPathComponent("bed.wav")
            let samples = (0..<48000).map { Float(sin(Double($0) * 0.06) * 0.3) }
            try AudioFiles.writeWAV(samples, sampleRate: 48000, to: source)
            var p = Project(name: "short", size: [160, 90], fps: 30)
            var ref = AudioRef(src: "bed.wav")
            ref.role = "music"
            p.soundtrack = [ref]
            p.soundTail = 0.2
            let scenes = [Scene(id: "one", duration: 0.3), Scene(id: "two", duration: 0.3)]
            let output = project.url.appendingPathComponent("movie.mp4")
            let exporter = Exporter(renderer: try Renderer())
            _ = try exporter.export(scenes: scenes, project: p, assets: assets, to: output, options: ExportOptions())
            let actual = try Stereo.read(output)
            #expect(abs(actual.duration - 0.8) < 0.07)
            for time in [0.15, 0.30, 0.66] {
                let start = Int(time * Stereo.rate)
                #expect(actual.l.dropFirst(start).prefix(960).map(abs).max() ?? 0 > 0.03)
            }
            try FileManager.default.removeItem(at: source)
            #expect(throws: (any Error).self) {
                try ProjectSound.checkedMix(scenes: scenes, counts: [9, 9], fps: 30, project: p, assets: assets)
            }
            try FileManager.default.createSymbolicLink(at: source, withDestinationURL: output)
            #expect(throws: (any Error).self) {
                try ProjectSound.checkedMix(scenes: scenes, counts: [9, 9], fps: 30, project: p, assets: assets)
            }
        }
    }
}

extension TimelineSettingsTests {
    @Test func directionIsAProjectPreferenceAndDoesNotRemixClips() throws {
        var scene = Scene(id: "spot", duration: 4)
        scene.sounds = [AudioRef(src: "room.wav")]
        scene.soundIntensity = .balanced
        let p = try TempProject("sound-direction", scenes: [scene])
        defer { p.remove() }
        let server = MCPServer(projectPath: p.url.path)
        let tool = try #require(server.tools.first { $0.name == "project_update" })
        let old = try p.store.scene("spot")
        _ = try tool.run([
            "audioDirection": [
                "music": "effects", "character": "tactile", "space": "close", "perspective": "subject",
                "intensity": "sparse",
                "externalMusic": false,
            ]
        ])
        let disk = try ProjectStore(url: p.url)
        let preference = try #require(disk.project.audioDirection)
        #expect(preference.music == .effects && preference.character == .tactile)
        #expect(preference.intensity == .sparse && preference.space == .close)
        #expect(preference.perspective == .subject)
        #expect(server.soundBrief().contains("subject"))
        #expect(ProjectScript.orientation(disk, scene: "spot").contains("subject"))
        #expect(throws: (any Error).self) { _ = try tool.run(["audioDirection": ["perspective": "wrong"]]) }
        #expect(try ProjectStore(url: p.url).project.audioDirection == preference)
        #expect(preference.externalMusic == false)
        #expect(try disk.scene("spot") == old)
        #expect(server.soundBrief().contains("tactile"))
        #expect(ProjectScript.orientation(disk, scene: "spot").contains("sparse"))
        #expect(throws: (any Error).self) { _ = try tool.run(["audioDirection": ["music": "wrong"]]) }
        _ = try tool.run(["audioDirection": [:]])
        #expect(try ProjectStore(url: p.url).project.audioDirection == nil)
    }
}
