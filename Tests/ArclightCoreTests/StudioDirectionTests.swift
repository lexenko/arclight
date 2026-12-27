import Foundation
import Testing

@testable import ArclightCore
@testable import ArclightMCP

struct StudioDirectionTests {
    @Test func firstPassPairsEitherMediumAndReviewsOnceInTheSameScene() {
        let blank = Scene(id: "first", duration: 3)
        var pair = blank
        pair.nodes = [Node(id: "item", type: "box")]
        pair.sounds = [AudioRef(src: "contact.wav")]
        for pictureFirst in [true, false] {
            var direction = StudioDirection()
            var first = pair
            if pictureFirst { first.sounds = nil } else { first.nodes = [] }
            let picture = "scene_apply", sound = "sound_phrase"
            #expect(direction.reminder(after: "scene_create", args: [:], scene: blank, now: 1) == nil)
            let hint = direction.reminder(
                after: pictureFirst ? picture : sound, args: [:], scene: first, before: blank, now: 2)
            #expect(hint?.contains("both motion and sound") == true)
            var other = pair
            other.id = "another"
            #expect(direction.reminder(after: "scene_create", args: [:], scene: other, now: 3) == nil)
            let check = direction.reminder(
                after: pictureFirst ? sound : picture, args: [:], scene: pair, before: first,
                canListen: pictureFirst, now: 4)
            #expect(check?.contains("picture:true") == true)
            #expect(check?.contains("audio_listen") == pictureFirst)
            #expect(check?.contains("mix_check") == !pictureFirst)
            #expect(direction.reminder(after: picture, args: [:], scene: pair, before: pair, now: 5) == nil)
        }
    }

    @Test func existingWorkAndShortScenesDoNotStartAStudy() {
        var direction = StudioDirection()
        var scene = Scene(id: "first", duration: 0.5)
        scene.nodes = [Node(id: "item", type: "box")]
        #expect(direction.reminder(after: "scene_create", args: [:], scene: scene, now: 1) == nil)
        scene.duration = 5
        #expect(direction.reminder(after: "scene_apply", args: [:], scene: scene, before: scene, now: 2) == nil)
        var mix = Scene(id: "first", duration: 5)
        mix.sounds = [AudioRef(src: "keep.wav")]
        scene.sounds = mix.sounds
        #expect(direction.reminder(after: "scene_apply", args: [:], scene: scene, before: mix, now: 3) == nil)
        #expect(
            direction.reminder(after: "scene_create", args: [:], scene: scene, now: 4)?.contains("mix_check") == true)
    }

    @Test func ongoingPlanRemindersWaitForRealWorkAndStopWhenDone() {
        var direction = StudioDirection()
        let active: [String: JSONValue] = ["goal": "A cut", "steps": [["title": "Test weight", "status": "active"]]]
        let done: [String: JSONValue] = ["goal": "A cut", "steps": [["title": "Test weight", "status": "done"]]]
        func after(_ name: String, _ time: Double, _ args: [String: JSONValue] = [:], _ scene: Scene? = nil) -> String?
        {
            direction.reminder(after: name, args: args, scene: scene, now: time)
        }
        #expect(after("render_frames", 11) == nil)
        #expect(after("update_plan", 12, active) == nil)
        #expect(after("render_frames", 30) == nil)
        #expect(after("guide", 80) == nil)
        #expect(after("render_frames", 81)?.contains("chat update") == true)
        #expect(after("sound_phrase", 82) == nil)
        var scene = Scene(id: "image", duration: 3)
        scene.nodes = [Node(id: "item", type: "box")]
        #expect(after("scene_create", 85, [:], scene)?.contains("locked tracks") == true)
        #expect(after("scene_create", 86, [:], scene) == nil)
        #expect(after("update_plan", 88, done) == nil)
        #expect(after("mix_check", 150) == nil)
    }

    @Test func reviewUsesPostMixContactAndDistinctWrittenAttacks() throws {
        var scene = Scene(id: "scene", duration: 6)
        let rate = Stereo.rate
        let rows = (0..<8).map { [Double($0), 0.0, -14] }
        var ref = AudioRef(src: "part.wav")
        ref.role = "sfx"; ref.id = "contact"
        ref.offset = 1; ref.trim = 0.5
        ref.phrase = SoundPhrase(voice: "knock", bpm: 120, notes: rows)
        var file = Stereo(count: Int(4 * rate))
        for time in [0, 0.5, 1, 1.5, 2, 2.5, 3, 3.5] {
            let i = Int(time * rate)
            for frame in i..<(i + 720) { file.r[frame] = time == 2.5 ? 0.7 : 0.05 }
        }
        var stem = try #require(SceneMix.stem(ref, file: file, duration: 6))
        #expect(CutPerformance.contact(scene, stems: [stem], fps: 30) == nil)
        var node = Node(id: "light", type: "box")
        node.start = 3
        scene.nodes = [node]
        let focus = try #require(CutPerformance.contact(scene, stems: [stem], fps: 30))
        #expect(abs(focus.time - 3) < 0.05)
        #expect(focus.frames.first! < 3 && focus.frames.last! > 3)
        #expect(focus.frames == Array(Set(focus.frames)).sorted())
        #expect(CutPerformance.repeatedPart([stem], canListen: true)?.contains("7 times") == true)
        #expect(CutPerformance.repeatedPart([stem], canListen: false)?.contains("audio_listen") == false)
        stem.ref.reverse = true
        #expect(CutPerformance.repeatedPart([stem], canListen: true) == nil)
        stem.ref.reverse = nil
        stem.isReference = true
        #expect(CutPerformance.contact(scene, stems: [stem], fps: 30) == nil)
        #expect(CutPerformance.repeatedPart([stem], canListen: true) == nil)
        stem.isReference = false
        stem.audio = Stereo(count: stem.audio.count)
        #expect(CutPerformance.repeatedPart([stem], canListen: true) == nil)
        #expect(CutPerformance.contact(scene, stems: [stem], fps: 30) == nil)
    }

    @Test(.requiresMetal) func auditionMatchesAnActualInstrumentSwapAndRequiresPermission() async throws {
        try await offPool {
            let project = try TempProject("alternate", scenes: [Scene(id: "main", duration: 3)])
            defer { project.remove() }
            let server = MCPServer(projectPath: project.url.path, chat: true, audioInput: true)
            let listen = try #require(server.tools.first { $0.name == "audio_listen" })
            let score = try #require(server.tools.first { $0.name == "sound_phrase" })
            _ = try score.run([
                "scene": "main",
                "parts": [
                    [
                        "id": "lead", "voice": "piano", "notes": [[0.2, 60, -14, 0.4], [0.8, 62, -12, 0.33]],
                        "role": "music",
                        "at": 0.1, "lowpass": 9000, "pan": 0.1,
                    ],
                    ["id": "bass", "voice": "wood", "notes": [[0.3, 0, -18], [1, 1, -14]]],
                ],
            ])
            try project.store.reload()
            let scene = try project.store.scene("main")
            let assets = project.store.assetsURL
            func files() throws -> Set<String> {
                Set(try FileManager.default.contentsOfDirectory(atPath: assets.path))
            }
            let before = try files()
            let request: JSONValue = ["id": "lead", "voice": "felt"]
            let args: [String: JSONValue] = [
                "scene": "main", "duration": 2, "picture": true, "compare": true, "recast": request,
            ]
            for bad: [String: JSONValue] in [
                ["compare": false], ["omit": ["bass"]], ["recast": ["id": "lead", "voice": "piano"]],
                ["recast": ["id": "lead", "voice": "wood"]], ["recast": ["id": "lead", "sample": "source.wav"]],
                ["recast": ["id": "lead", "voice": "felt", "src": "x.wav"]],
                ["recast": ["id": "absent", "voice": "felt"]],
            ] {
                #expect(throws: ToolError.self) { try listen.run(args.merging(bad) { _, new in new }) }
            }
            #expect(throws: ToolError.self) { try listen.run(args) }
            let connection = server.listeningConnection
            server.authorization.approve = {
                $0.capability == .audioReview && $0.listeningScope?.connection == connection
                    && $0.listeningScope?.scene == "main" && $0.detail.contains("recast")
            }
            let response = try listen.run(args)
            #expect(response.compactMap { $0["type"]?.string } == ["text", "image", "audio"])
            #expect(response.first?["text"]?.string?.contains("B recast") == true)
            #expect(server.lastMixAudition == nil)
            try project.store.reload()
            #expect(try project.store.scene("main") == scene)
            #expect(try files() == before)
            let audition = try MCPServer.alternateTake(request, in: scene)
            let preview = try AudioReviewPreparer.sceneMaster(scene, assets: assets, audition: audition)
            _ = try score.run(["scene": "main", "parts": [["id": "lead", "voice": "felt", "replace": true]]])
            try project.store.reload()
            let after = try project.store.scene("main")
            let saved = try AudioReviewPreparer.sceneMaster(after, assets: assets)
            let original = try AudioReviewPreparer.sceneMaster(scene, assets: assets)
            #expect(preview.l != original.l)
            #expect(zip(preview.l, saved.l).allSatisfy { abs($0 - $1) < 0.00001 })
            #expect(zip(preview.r, saved.r).allSatisfy { abs($0 - $1) < 0.00001 })
        }
    }
}
