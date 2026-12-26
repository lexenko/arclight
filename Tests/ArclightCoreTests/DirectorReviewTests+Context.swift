import Foundation
import Testing

@testable import ArclightCore
@testable import ArclightEditor
@testable import ArclightMCP

extension DirectorReviewTests {
    @Test func firstCutOpenChatDoesNotInjectRandomStudySeed() throws {
        let project = try TempProject("seed-gate")
        defer { project.remove() }
        let note = ChatEditorNote(
            text: "<editor>workspace: motion</editor>", hasArtwork: false, blankMotionProject: true)
        let transcript = ChatTranscript()

        // Make it for me (firstCut -> stages = []) MUST NOT inject a random study seed.
        #expect(ChatController.creativeDirection(editor: note, style: nil, transcript: transcript, stages: []) == nil)
        // World-only stage also MUST NOT inject a random study seed.
        #expect(
            ChatController.creativeDirection(editor: note, style: nil, transcript: transcript, stages: [.world]) == nil)
        // Look stage explicitly enables study exploration.
        let lookSeed = ChatController.creativeDirection(
            editor: note, style: nil, transcript: transcript, stages: [.world, .look])
        #expect(lookSeed != nil)
        #expect(lookSeed?.contains("<creative_direction>") == true)
    }

    @Test func reviewKeepsFeedbackMeaningAfterAnAudioRepair() throws {
        for hadScore in [true, false] {
            var transcript = ChatTranscript()
            let scored = AudioSceneState(roles: ["music"])
            let quiet = AudioSceneState()
            var feedback = ChatItem(kind: .user, text: "No music")
            feedback.audioFeedback = BriefPromise.resolveNegation(feedback.text, against: hadScore ? scored : quiet)
            transcript.items = [ChatItem(kind: .user, text: "Make an essay opening"), feedback]
            let saved = try JSONDecoder().decode(ChatTranscript.self, from: JSONEncoder().encode(transcript))
            let analysis = BriefPromise.extract(from: saved, currentAudio: hadScore ? quiet : scored)
            #expect(analysis.expectsMusic == !hadScore)
            #expect(analysis.explicitSilence == hadScore)
        }
    }

    @Test func negativeFeedbackIsResolvedAgainstCurrentCutState() {
        let scoreless = AudioSceneState(roles: ["sfx", "ambience"], clipCount: 3)
        let scored = AudioSceneState(roles: ["music", "sfx"], clipCount: 2)

        // "2. No music" on a scoreless cut -> missing music.
        let missing = BriefPromise.resolveNegation("2. No music", against: scoreless)
        #expect(missing?.meaning == .missing)
        #expect(missing?.target == "music")

        // "No music" on a scored cut -> remove/keep out.
        let remove = BriefPromise.resolveNegation("No music", against: scored)
        #expect(remove?.meaning == .remove)
        #expect(remove?.target == "music")

        // Explicit silence phrasing on a scoreless cut -> explicitSilence.
        let silence = BriefPromise.resolveNegation("Keep it scoreless, silence only.", against: scoreless)
        #expect(silence?.meaning == .explicitSilence)

        // End-to-end BriefPromise.extract with follow-up feedback against scoreless vs scored cut.
        let scorelessAnalysis = BriefPromise.extract(
            userTurns: [
                "Philosophical essay opening about wanting more.",
                "1. Fake tear\n2. No music\n3. Not cinematic",
            ],
            currentAudio: scoreless)
        #expect(scorelessAnalysis.expectsMusic)
        #expect(!scorelessAnalysis.explicitSilence)
        #expect(scorelessAnalysis.promises.contains { $0.kind == .music })

        let scoredRemovalAnalysis = BriefPromise.extract(
            userTurns: [
                "Philosophical essay opening about wanting more.",
                "No music",
            ],
            currentAudio: scored)
        #expect(!scoredRemovalAnalysis.expectsMusic)
        #expect(scoredRemovalAnalysis.explicitSilence)
        #expect(scoredRemovalAnalysis.promises.contains { $0.kind == .silence })
    }

    @Test func directorEyeSettingHonorsEnvironmentOverrideAndPersistedChoice() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(
            "director-eye-settings-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: dir) }
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let file = dir.appendingPathComponent("chat-settings.json")

        ChatSettings.withOverrideURL(file) {
            // Default is false when unset and env not set.
            #expect(ChatSettings.directorEye(environment: [:]) == false)
            // Env var ARCLIGHT_DIRECTOR_EYE=1 enables when setting is nil.
            #expect(ChatSettings.directorEye(environment: ["ARCLIGHT_DIRECTOR_EYE": "1"]) == true)
            // Explicit persisted false overrides env var.
            ChatSettings.directorEye = false
            #expect(ChatSettings.directorEye(environment: ["ARCLIGHT_DIRECTOR_EYE": "1"]) == false)
            // Explicit persisted true stays true even without env var.
            ChatSettings.directorEye = true
            #expect(ChatSettings.directorEye(environment: [:]) == true)
        }
    }

    @Test func macroFirstRegionHintAppearsBeforeReviewCutAndClearsAfterward() throws {
        let project = try TempProject("macro-hint")
        defer { project.remove() }
        let server = MCPServer(projectPath: project.url.path, chat: true)
        @discardableResult func call(_ name: String, _ args: [String: JSONValue]) throws -> String {
            let tool = try #require(server.tools.first { $0.name == name })
            return try tool.run(args).compactMap { $0["text"]?.string }.joined(separator: "\n")
        }
        try call(
            "scene_create",
            [
                "id": "main", "duration": 4,
                "nodes": [["id": "box", "type": "shape", "width": 200, "height": 200, "x": 400, "y": 300]],
            ])

        // Premature region crop on brand-new rev 1 scene gets non-blocking macro-first hint.
        let before = try call("render_frames", ["scene": "main", "region": [300, 200, 200, 200], "time": 0.5])
        #expect(before.contains("native 1:1 PNG"))
        #expect(before.contains("review_cut"))

        // A region or four arbitrary frames cannot verify an edited cut.
        _ = try call("render_frames", ["scene": "main", "times": [0, 0.1, 0.2, 0.3]])
        #expect(try call("project_check", [:]).contains("review_cut"))
        let external = MCPServer(projectPath: project.url.path)
        let check = try #require(external.tools.first { $0.name == "project_check" })
        #expect(try check.run([:]).first?["text"]?.string == "no problems")
        // After review_cut, subsequent region crops no longer show the hint.
        _ = try call("review_cut", ["scene": "main"])
        let after = try call("render_frames", ["scene": "main", "region": [300, 200, 200, 200], "time": 0.5])
        #expect(after.contains("native 1:1 PNG"))
        #expect(!after.contains("Hint: finish a complete playable cut"))
        #expect(try call("project_check", [:]) == "no problems")
        try call("scene_apply", ["scene": "main", "ops": [["op": "set", "id": "box", "x": 500]]])
        #expect(try call("project_check", [:]).contains("review_cut"))
    }
}
