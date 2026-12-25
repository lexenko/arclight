import Foundation
import Testing

@testable import ArclightCore
@testable import ArclightMCP

@Suite(.serialized) struct SceneBatchTests {
    private func run(_ s: MCPServer, _ name: String, _ args: [String: JSONValue]) throws -> String {
        let tool = try #require(s.tools.first { $0.name == name })
        return try tool.run(args).compactMap { $0.object?["text"]?.string }.joined(separator: "\n")
    }

    private func sceneA() -> ArclightCore.Scene {
        var s = ArclightCore.Scene(id: "a", duration: 5)
        s.nodes = [
            Node(id: "title", type: "text", props: ["text": .value("Hi"), "size": .value(40)]),
            Node(id: "dot", type: "shape", props: ["fill": .value("#FF0000")]),
            Node(id: "pic", type: "image", props: ["src": .value("pic.png")]),
        ]
        s.audio = AudioRef(src: "voice.wav")
        var clip = AudioRef(src: "pop.wav"); clip.id = "pop"; clip.offset = 1; clip.gain = 0.7
        s.sounds = [clip]
        s.loudness = -14
        return s
    }

    @Test func roomAndLoopsAreVisibleToSoundEditors() throws {
        var scene = sceneA()
        scene.room = RoomSpace(preset: .chamber, mix: 0.3)
        scene.sounds?[0].loop = true
        scene.sounds?[0].loopFade = 0.2
        scene.sounds?[0].send = 0.7
        let audio = SceneBatch.slice(scene, section: .sounds).object
        #expect(audio?["room"]?.object?["preset"]?.string == "chamber")
        #expect(SceneBatch.slice(scene, section: .meta).object?["room"] == nil)
        #expect(SceneBatch.soundLines(scene, detail: .outline).contains { $0.contains("chamber") })
        let tp = try TempProject("roomoutline", scenes: [scene])
        defer { tp.remove() }
        let outline = Outline.scene(scene, project: tp.store.project)
        #expect(outline.contains("room: chamber"))
        #expect(outline.contains("loopFade 0.2"))
        #expect(outline.contains("send 0.7"))
    }

    private func sceneB() -> ArclightCore.Scene {
        var s = ArclightCore.Scene(id: "b", duration: 4)
        s.nodes = [Node(id: "title", type: "text", props: ["text": .value("Next"), "size": .value(60)])]
        return s
    }

    private func sceneC() -> ArclightCore.Scene {
        var s = ArclightCore.Scene(id: "c", duration: 3)
        s.nodes = [Node(id: "box", type: "shape", props: ["fill": .value("#00FF00")])]
        return s
    }

    private func draftD() -> ArclightCore.Scene {
        var s = ArclightCore.Scene(id: "look", duration: 2)
        s.draft = true
        s.nodes = [Node(id: "t", type: "text", props: ["text": .value("Draft")])]
        return s
    }

    @Test func batchReadsAreCompactAndSectionSelective() throws {
        let tp = try TempProject("batchread", scenes: [sceneA(), sceneB(), sceneC(), draftD()])
        defer { tp.remove() }
        let server = MCPServer(projectPath: tp.url.path)

        let all = try run(server, "scene_get", ["scenes": ["*"], "detail": "outline"])
        #expect(all.contains("scene a rev") && all.contains("scene b rev") && all.contains("scene c rev"))
        #expect(all.contains("scene look rev") && all.contains("draft"))
        #expect(!all.contains("Cut review"), "batch reads skip per-scene cut hints")

        let single = try run(server, "scene_get", ["scene": "a"])
        #expect(single.contains("Cut review"), "legacy single outline keeps cut hints")
        #expect(single.contains("render_frames"), "legacy single outline keeps the image reminder")

        let tree = try run(server, "scene_get", ["scenes": ["a"], "detail": "tree", "section": "nodes"])
        #expect(tree.contains("title text") && tree.contains("dot shape") && tree.contains("pic image"))
        #expect(!tree.contains("text=Hi"), "tree omits property values")

        let nodesOutline = try run(server, "scene_get", ["scenes": ["a"], "detail": "outline", "section": "nodes"])
        #expect(nodesOutline.contains("text=Hi"))
        #expect(!nodesOutline.contains("voice.wav"), "nodes section omits sound")

        let sounds = try run(server, "scene_get", ["scenes": ["a"], "detail": "full", "section": "sounds"])
        #expect(sounds.contains("\"sounds\"") && sounds.contains("voice.wav") && sounds.contains("\"loudness\""))
        #expect(!sounds.contains("\"nodes\""))

        let selected = try run(server, "scene_get", ["scene": "a", "section": "sounds", "ids": ["pop", "dot"]])
        #expect(selected.contains("pop.wav") && selected.contains("not found: dot"))
        #expect(!selected.contains("voice.wav") && !selected.contains("title"))

        let picked = try run(server, "scene_get", ["scene": "a", "ids": ["dot"], "section": "nodes", "full": true])
        #expect(picked.contains("FF0000") && !picked.contains("title") && !picked.contains("voice.wav"))

        let meta = try run(server, "scene_get", ["scenes": ["a"], "detail": "outline", "section": "meta"])
        #expect(meta.contains("1920x1080") && meta.contains("markers") == false)
        #expect(!meta.contains("title text"), "meta section omits nodes")

        let full = try run(server, "scene_get", ["scenes": ["a"], "detail": "full"])
        #expect(full.contains("\"nodes\"") && full.contains("\"sounds\"") && full.contains("\"rev\""))

        let missing = try run(server, "scene_get", ["scenes": ["a", "zzz"]])
        #expect(missing.contains("not found: zzz"))

        let singleMeta = try run(server, "scene_get", ["scene": "a", "section": "meta"])
        #expect(singleMeta.contains("1920x1080") && !singleMeta.contains("Cut review"))

        let batch3 = try run(server, "scene_get", ["scenes": ["a", "b", "c"], "detail": "outline"])
        let singles = try ["a", "b", "c"].map { try run(server, "scene_get", ["scene": $0]) }.joined()
        #expect(batch3.utf8.count < singles.utf8.count, "batch outline is smaller than per-scene outlines")
    }

    @Test func batchReadRejectsAmbiguousArgs() throws {
        let tp = try TempProject("batchargs", scenes: [sceneA()])
        defer { tp.remove() }
        let server = MCPServer(projectPath: tp.url.path)
        #expect(throws: (any Error).self) { try run(server, "scene_get", ["scene": "a", "scenes": ["a"]]) }
        #expect(throws: (any Error).self) { try run(server, "scene_get", ["scenes": ["a"], "ids": ["title"]]) }
        #expect(throws: (any Error).self) { try run(server, "scene_get", ["scenes": ["a"], "detail": "bogus"]) }
        #expect(throws: (any Error).self) { try run(server, "scene_get", ["scenes": ["a"], "section": "bogus"]) }
        #expect(throws: (any Error).self) { try run(server, "scene_get", ["scenes": []]) }
        #expect(throws: (any Error).self) {
            try run(server, "scene_get", ["scene": "a", "detail": "tree", "full": true])
        }
        #expect(throws: (any Error).self) { try run(server, "scene_get", [:]) }
    }

    @Test(.requiresMetal) func batchApplyLocksPrevalidatesAndReportsPartialFailure() throws {
        let tp = try TempProject("batchwrite", scenes: [sceneA(), sceneB(), sceneC()])
        defer { tp.remove() }
        let server = MCPServer(projectPath: tp.url.path)
        let store = tp.store
        let ra = store.scenes["a"]!.rev
        let rb = store.scenes["b"]!.rev
        let rc = store.scenes["c"]!.rev

        let edits: JSONValue = [
            ["scene": "a", "rev": .number(Double(ra)), "ops": [["op": "set", "id": "title", "size": 120]]],
            ["scene": "b", "rev": 999, "ops": [["op": "set", "id": "title", "size": 50]]],
            ["scene": "c", "rev": .number(Double(rc)), "ops": [["op": "set", "id": "missing", "x": 1]]],
        ]
        let out = try run(server, "scene_apply", ["edits": edits])
        #expect(out.contains("1 saved, 2 failed"))
        #expect(out.contains("saved a rev"))
        #expect(out.contains("failed b") && out.contains("stale rev"))
        #expect(out.contains("failed c"))

        try store.reload()
        #expect(store.scenes["a"]!.rev == ra + 1)
        #expect(store.scenes["b"]!.rev == rb, "stale edit did not write")
        #expect(store.scenes["c"]!.rev == rc, "invalid edit did not write")
        #expect(store.scenes["a"]!.node("title")!.props["size"] == .value(120))

        let nowB = store.scenes["b"]!.rev
        let retry = try run(
            server, "scene_apply",
            [
                "edits": [
                    ["scene": "b", "rev": .number(Double(nowB)), "ops": [["op": "set", "id": "title", "size": 50]]]
                ]
            ])
        #expect(retry.contains("1 saved, 0 failed"), "retry with the reported rev succeeds")

        try store.reload()
        let before = store.scenes["a"]!.rev
        let strict = try run(
            server, "scene_apply",
            [
                "strict": true,
                "edits": [
                    ["scene": "a", "rev": .number(Double(before)), "ops": [["op": "set", "id": "title", "size": 90]]],
                    ["scene": "b", "rev": 999, "ops": [["op": "set", "id": "title", "size": 1]]],
                ],
            ])
        #expect(strict.contains("strict: nothing saved") && strict.contains("0 saved"))
        try store.reload()
        #expect(store.scenes["a"]!.rev == before, "strict saved nothing")
    }

    @Test(.requiresMetal) func batchApplyEditsSoundAndKeepsLegacySingle() throws {
        let tp = try TempProject("batchsound", scenes: [sceneA()])
        defer { tp.remove() }
        let server = MCPServer(projectPath: tp.url.path)
        let store = tp.store
        let ra = store.scenes["a"]!.rev

        let edits: JSONValue = [
            [
                "scene": "a", "rev": .number(Double(ra)),
                "ops": [
                    ["op": "sound", "id": "whoosh", "src": "pop.wav", "offset": 2, "gain": 0.5],
                    ["op": "sound", "id": "pop", "gain": 0.2],
                    ["op": "scene", "loudness": -16],
                ],
            ]
        ]
        let out = try run(server, "scene_apply", ["edits": edits])
        #expect(out.contains("1 saved, 0 failed"))
        try store.reload()
        let a = store.scenes["a"]!
        #expect(a.sound("whoosh") != nil && a.sound("pop")?.gain == 0.2 && a.loudness == -16)

        let remove = try run(
            server, "scene_apply",
            [
                "edits": [
                    [
                        "scene": "a", "rev": .number(Double(a.rev)),
                        "ops": [["op": "sound", "id": "whoosh", "remove": true]],
                    ]
                ]
            ])
        #expect(remove.contains("1 saved"))
        try store.reload()
        #expect(store.scenes["a"]!.sound("whoosh") == nil)

        let rev = store.scenes["a"]!.rev
        let legacy = try run(
            server, "scene_apply",
            ["scene": "a", "rev": .number(Double(rev)), "ops": [["op": "set", "id": "title", "size": 80]]])
        #expect(legacy.contains("saved a rev"), "legacy single-scene apply still works")

        #expect(throws: (any Error).self) {
            try run(
                server, "scene_apply",
                ["scene": "a", "edits": [["scene": "a", "rev": 1, "ops": [["op": "set", "id": "title", "size": 1]]]]])
        }
        let noRev = try run(
            server, "scene_apply", ["edits": [["scene": "a", "ops": [["op": "set", "id": "title", "size": 1]]]]])
        #expect(noRev.contains("needs 'rev'"))
        let nf = try run(
            server, "scene_apply",
            ["edits": [["scene": "zzz", "rev": 0, "ops": [["op": "set", "id": "x", "size": 1]]]]])
        #expect(nf.contains("failed zzz: not found"))
    }

    @Test(.requiresMetal) func batchApplyCancellationLeavesSavedScenesIntact() throws {
        let tp = try TempProject("batchcancel", scenes: [sceneA(), sceneB(), sceneC()])
        defer { tp.remove() }
        defer { SceneBatchControl.reset() }
        let server = MCPServer(projectPath: tp.url.path)
        let store = tp.store
        func edits() -> JSONValue {
            [
                [
                    "scene": "a", "rev": .number(Double(store.scenes["a"]!.rev)),
                    "ops": [["op": "set", "id": "title", "size": 11]],
                ],
                [
                    "scene": "b", "rev": .number(Double(store.scenes["b"]!.rev)),
                    "ops": [["op": "set", "id": "title", "size": 22]],
                ],
                [
                    "scene": "c", "rev": .number(Double(store.scenes["c"]!.rev)),
                    "ops": [["op": "set", "id": "box", "fill": "#0000FF"]],
                ],
            ]
        }

        SceneBatchControl.beforeCommit = { id in if id == "b" { SceneBatchControl.cancel() } }
        let out = try run(server, "scene_apply", ["edits": edits()])
        #expect(out.contains("1 saved, 0 failed, 2 cancelled"))
        #expect(out.contains("saved a rev") && out.contains("cancelled b") && out.contains("cancelled c"))
        try store.reload()
        #expect(store.scenes["a"]!.node("title")!.props["size"] == .value(11))
        #expect(store.scenes["b"]!.node("title")!.props["size"] == .value(60), "cancelled scene unchanged")
        #expect(store.scenes["c"]!.node("box")!.props["fill"] == .value("#00FF00"))

        SceneBatchControl.reset()
        SceneBatchControl.cancel()
        let out2 = try run(server, "scene_apply", ["edits": edits()])
        #expect(out2.contains("0 saved, 0 failed, 3 cancelled"))
        try store.reload()
        #expect(store.scenes["b"]!.node("title")!.props["size"] == .value(60))
    }
}
