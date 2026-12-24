import ArclightPrompts
import Foundation
import Testing

@testable import ArclightCore
@testable import ArclightMCP

@Suite(.serialized) struct GestureAndIdentityTests {
    @Test func siteDesignSurvivesPlainTextExtraction() {
        let html = """
            <meta name="theme-color" content="#103653">
            <link href="/fonts/Example-Sans.woff2" as="font">
            <style>.item{color:#FF6a00;font-family:'News Sample', serif}</style>
            <script>const example = '<path fill="#123456">'</script>
            <!-- <circle fill="#abcdef"> -->
            <svg><pattern height="18" width="24"><rect fill='#FF6A00'/></pattern>
            <path stroke="#f0f"/></svg><p>On the road</p>
            """
        #expect(PublicPage.extract(html) == "On the road")
        let hints = PublicPage.appearance(html)
        for hint in ["#103653", "Example-Sans", "News Sample", "#FF6A00 ×2", "#F0F", "rect ×1", "path ×1", "24×18"] {
            #expect(hints.contains(hint))
        }
        #expect(!hints.contains("123456"))
        #expect(!hints.contains("ABCDEF"))
        #expect(PublicPage.appearance("<p>some #FFF copy</p><a href='#ddd'>title</a>").isEmpty)
    }

    @Test func keyboardUsesVisibleGlyphsAndPlacesOneEditableClip() throws {
        var scene = Scene(id: "letters", duration: 4)
        scene.fps = 30
        var node = Node(
            id: "line", type: "text",
            props: ["text": .value("I am"), "reveal": .value(["duration": 0.01, "delay": 0.2, "stagger": 0.1])])
        node.start = 0.5
        scene.nodes = [node]
        let box = try TempProject(scenes: [scene])
        defer { box.remove() }
        let times = GestureEdit.contacts(node, in: scene, project: box.store.project)
        let expected: [Double] = [22.0 / 30, 25.0 / 30, 28.0 / 30]
        #expect(times == expected)
        let server = MCPServer(projectPath: box.url.path, chat: true, audioInput: true)
        let fit = try #require(server.advertisedTools().first { $0.name == "sound_fit" })
        _ = try fit.run(["scene": "letters", "gesture": "keys", "node": "line"])
        let store = try #require(server.store)
        let edited = try store.scene(scene.id)
        #expect(edited.sounds?.count == 1)
        let key = try #require(edited.sounds?.first)
        #expect(abs((key.offset ?? 0) - 22.0 / 30) < 0.001)
        #expect(key.role == "sfx")
        #expect(key.follow == "line")
        let sound = try Stereo.read(box.store.assetsURL.appendingPathComponent(key.src))
        #expect(abs(sound.duration - 0.3) < 1e-5)
        #expect(sound.peak > 0.1)
        _ = try fit.run(["scene": "letters", "gesture": "trace", "at": 1, "duration": 2.9])
        #expect(try store.scene(scene.id).sounds?.count == 2)
        #expect(throws: ToolError.self) {
            try fit.run(["scene": "letters", "gesture": "trace", "at": 1, "duration": 4])
        }
        #expect(throws: ToolError.self) { try fit.run(["scene": "letters", "gesture": "keys", "times": [1, 5]]) }
    }

    @Test func keysKeepPausesAndTraceDoesNotClickOrDropAtSplice() throws {
        let keys = try GestureEdit.keys([2, 2.08, 2.75, 2.88])
        #expect(keys.l[10000..<34000].allSatisfy { $0 == 0 })
        #expect(keys.l[36000..<39000].contains { abs($0) > 0.05 })
        #expect(throws: ModelError.self) { try GestureEdit.keys([1, 0, 3]) }
        #expect(throws: ModelError.self) { try GestureEdit.keys([0, 1e20]) }
        #expect(throws: ModelError.self) { try GestureEdit.trace(.nan) }
        let stroke = try GestureEdit.trace(3)
        #expect(stroke.count == 144000)
        #expect(stroke.l.first == 0 && stroke.l.last == 0)
        for start in stride(from: 0, to: stroke.count, by: 4800) {
            #expect(stroke.l[start..<start + 4800].contains { abs($0) > 0.001 })
        }
    }

    @Test func reviewDistinguishesIsolatedHitsFromTravelAndSilence() throws {
        var scene = Scene(id: "path", duration: 3)
        scene.nodes = [
            Node(
                id: "ink", type: "shape",
                props: ["trim": .keys([Keyframe(t: 0, v: [0, 0]), Keyframe(t: 1, v: [0, 1])])])
        ]
        let ref = AudioRef(src: "test.wav")
        let hit = try #require(SceneMix.stem(ref, file: GestureEdit.keys([0]), duration: 3))
        let body = try #require(SceneMix.stem(ref, file: GestureEdit.trace(1), duration: 3))
        #expect(!MCPServer.gestureNotes(scene, stems: [hit]).isEmpty)
        #expect(MCPServer.gestureNotes(scene, stems: [body]).isEmpty)
        #expect(MCPServer.gestureNotes(scene, stems: []).isEmpty)
        let copies = ["foley-switch.wav"] + (2...5).map { "foley-switch-\($0).wav" }
        #expect(!MCPServer.repetitionNotes(copies.map { AudioRef(src: $0) }).isEmpty)
        #expect(MCPServer.repetitionNotes((1...5).map { AudioRef(src: "sample-\($0).wav") }).isEmpty)
    }

    @Test func comparisonTargetsARealPassageAndRespectsSilentClips() {
        var scene = Scene(id: "compare", duration: 15)
        var bed = AudioRef(src: "music.mp3")
        bed.id = "bed"
        bed.role = "music"
        scene.sounds =
            [bed]
            + ["pad", "veil", "switch", "switch-2", "wind"].enumerated().map { i, name in
                var clip = AudioRef(src: "foley-" + name + ".wav")
                clip.id = name
                clip.offset = 10 + Double(i)
                return clip
            }
        let result = MCPServer.materialComparison(scene)
        #expect(result?.contains("4 distinct") == true)
        #expect(result?.contains("switch-2") == true)
        scene.sounds?[5].mute = true
        #expect(MCPServer.materialComparison(scene) == nil)
        scene.sounds?[5].mute = false
        scene.sounds?[1].offset = 0
        #expect(MCPServer.materialComparison(scene) == nil)
    }
}
