import ArclightPrompts
import Foundation
import Testing

@testable import ArclightCore
@testable import ArclightMCP

@Suite(.serialized) struct MotionDirectionTests {
    @Test func localMotionSearchAndImport() async throws {
        let lib = SoundLibrary()
        let results = try await lib.search("digital signal", kind: .sfx, source: .local)
        #expect(results.first?.id == "motion-transfer")
        await #expect(throws: (any Error).self) { try await lib.get("motion-../other") }
        for take in MotionRecording.allCases {
            let item = try await lib.get(take.id)
            let duration = try await lib.measure(item).duration
            #expect(abs(duration - (item.duration ?? 0)) < 0.002)
            #expect((0..<duration).contains(item.contact ?? -1))
            #expect(item.credit.contains("Sound"))
            let edit = SoundPhrase(voice: take.id, notes: [[0.15, 0, -12]])
            #expect(try edit.render(available: 2).peak > 0.01)
        }
        try await offPool {
            let project = try TempProject(scenes: [Scene(id: "s", duration: 3)])
            defer { project.remove() }
            let server = MCPServer(projectPath: project.url.path, chat: true, audioInput: true)
            let insert = try #require(server.tools.first { $0.name == "sound_import" })
            let listen = try #require(server.advertisedTools().first { $0.name == "audio_listen" })
            _ = try listen.run(["take": "motion-transfer"])
            _ = try insert.run(["sound": "motion-transfer", "scene": "s", "contact_at": 1, "id": "pass"])
            try project.store.reload()
            let scene = try project.store.scene("s")
            let sound = try #require(scene.sound("pass"))
            #expect(abs((sound.offset ?? 0) - 0.905) < 0.001)
            let credit = try String(
                contentsOf: project.store.assetsURL.appendingPathComponent("CREDITS.md"), encoding: .utf8)
            #expect(credit.contains("generated with Sound"))
            #expect(SceneMix.render(scene, assets: project.store.assetsURL).mix.peak > 0.001)
        }
    }

    @Test func caretUsesChangedPositionsWithinTheLayer() throws {
        var scene = Scene(id: "typing", duration: 3)
        scene.fps = 30
        var caret = Node(
            id: "bar", type: "box",
            props: [
                "x": .keys([
                    Keyframe(t: 0, v: 0, ease: .hold), Keyframe(t: 0.101, v: 1, ease: .hold),
                    Keyframe(t: 0.104, v: 2, ease: .hold),
                    Keyframe(t: 0.201, v: 2, ease: .hold),
                    Keyframe(t: 0.4, v: 6, ease: .hold), Keyframe(t: 0.5, v: 10),
                ])
            ])
        caret.start = 0.5
        caret.end = 1
        scene.nodes = [caret]
        let project = try TempProject(scenes: [scene])
        defer { project.remove() }
        let times = GestureEdit.cursorContacts(caret, in: scene, project: project.store.project)
        #expect(times == [19.0 / 30, 0.9])
        let server = MCPServer(projectPath: project.url.path, chat: true, audioInput: true)
        let fit = try #require(server.advertisedTools().first { $0.name == "sound_fit" })
        #expect(throws: ToolError.self) {
            try fit.run(["scene": "typing", "gesture": "keys", "cursor": "bar", "times": [0.5]])
        }
        _ = try fit.run(["scene": "typing", "gesture": "keys", "cursor": "bar"])
        try project.store.reload()
        let sound = try #require(try project.store.scene("typing").sounds?.first)
        #expect(sound.follow == "bar")
        #expect(abs((sound.offset ?? 0) - 19.0 / 30) < 0.001)
    }

    @Test func inspectShortLastWordsWithoutChangingTheLayout() throws {
        var scene = Scene(id: "poster", duration: 4)
        func label(_ id: String, _ text: JSONValue, _ y: JSONValue) -> Node {
            Node(id: id, type: "text", props: ["text": .value(text), "size": .value(36), "y": .value(y)])
        }
        scene.nodes = [
            label("top", "Move the yellow", 0), label("bottom", "dial", 44),
            label("block", "Open the blue door\nnow", 220),
        ]
        let project = try TempProject(scenes: [scene])
        defer { project.remove() }
        #expect(LineBreakReview.candidates(scene, project: project.store.project) == ["bottom", "block"])
        scene.nodes[1].props["font"] = .value("Helvetica")
        scene.nodes[2].props["text"] = .value("Open the door\nwhen ready")
        #expect(LineBreakReview.candidates(scene, project: project.store.project).isEmpty)
    }

    @Test func cueReviewOnlyFlagsUncoveredMomentsOverMusic() throws {
        var scene = Scene(id: "fold", duration: 4)
        func move(_ id: String, _ key: String, _ start: Double) -> Node {
            var n = Node(id: id, type: "box", props: [key: .keys([Keyframe(t: 0, v: 0), Keyframe(t: 0.4, v: 60)])])
            n.start = start
            return n
        }
        var label = Node(id: "caption", type: "text", props: ["text": .value("Reserve")])
        label.start = 2.35
        scene.nodes = [
            move("left", "x", 1), move("right", "x", 1.2), move("paper", "width", 2),
            move("plate", "height", 2.25), label,
        ]
        func stem(_ at: Double, _ role: String, _ duration: Double) throws -> SceneMix.Stem {
            var ref = AudioRef(src: "clip.wav")
            ref.role = role
            ref.offset = at
            return try #require(SceneMix.stem(ref, file: GestureEdit.trace(duration), duration: 4))
        }
        let music = try stem(0, "music", 4)
        let elsewhere = try stem(0, "sfx", 0.2)
        #expect(MCPServer.accentNotes(scene, stems: [music]).isEmpty)
        #expect(MCPServer.accentNotes(scene, stems: [elsewhere]).isEmpty)
        let notes = MCPServer.accentNotes(scene, stems: [music, elsewhere])
        #expect(notes.count == 2)
        #expect(notes.first?.contains("left, right") == true)
        #expect(notes.last?.contains("paper") == true)
        let accents = try [stem(1, "sfx", 0.3), stem(2.2, "sfx", 0.2)]
        #expect(MCPServer.accentNotes(scene, stems: [music] + accents).isEmpty)
    }
}
