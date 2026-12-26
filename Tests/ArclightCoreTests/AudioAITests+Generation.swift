import AVFoundation
import Foundation
import Testing

@testable import ArclightCore
@testable import ArclightMCP

extension AudioAITests {
    @Test func preflightRoutingAllowlistAndClamping() throws {
        var r = AudioAI.Request(kind: .sfx, prompt: "door")
        r.duration = 40
        let sfx = try AudioAI.preflight(r)
        #expect(sfx.model == "elevenlabs/sound-effects/v3")
        #expect(sfx.seconds == 30 && sfx.clampedFrom == 40)
        #expect(sfx.submissionsAtMost == 1 && sfx.fallbackChain.isEmpty)
        #expect(sfx.priceNote.contains("fal.ai"))
        #expect(sfx.purpose == .effect)
        r.duration = 0.1
        let short = try AudioAI.preflight(r)
        #expect(short.seconds == 0.5 && short.clampedFrom == 0.1)

        var music = AudioAI.Request(kind: .music, prompt: "score")
        music.purpose = .score
        music.duration = 12
        let score = try AudioAI.preflight(music)
        #expect(score.model == "fal-ai/elevenlabs/music" && score.seconds == 12)
        #expect(score.submissionsAtMost == 1 && score.fallbackChain.isEmpty)
        #expect(score.purpose == .score)
        music.duration = 900
        #expect(try AudioAI.preflight(music).seconds == 600)

        var ambience = AudioAI.Request(kind: .sfx, prompt: "rain")
        ambience.purpose = .ambience
        ambience.duration = 20
        let shortBed = try AudioAI.preflight(ambience)
        #expect(shortBed.model == "elevenlabs/sound-effects/v3" && shortBed.seconds == 20)
        ambience.duration = 45
        let longBed = try AudioAI.preflight(ambience)
        #expect(longBed.model == "fal-ai/stable-audio-25/text-to-audio" && longBed.seconds == 45)
        #expect(longBed.fallbackChain.isEmpty)

        var plain = AudioAI.Request(kind: .sfx, prompt: "door")
        plain.duration = 2
        plain.maxAttempts = 3
        let noFallback = try AudioAI.preflight(plain)
        #expect(noFallback.submissionsAtMost == 1 && noFallback.fallbackChain.isEmpty)
        plain.fallback = true
        plain.maxAttempts = 1
        let capped = try AudioAI.preflight(plain)
        #expect(capped.submissionsAtMost == 1 && capped.fallbackChain.isEmpty)
        plain.maxAttempts = 2
        let fallback = try AudioAI.preflight(plain)
        #expect(fallback.submissionsAtMost == 2)
        #expect(fallback.fallbackChain == ["fal-ai/elevenlabs/sound-effects/v2"])
        var fallbackScore = AudioAI.Request(kind: .music, prompt: "score")
        fallbackScore.duration = 12
        fallbackScore.fallback = true
        fallbackScore.maxAttempts = 2
        #expect(try AudioAI.preflight(fallbackScore).fallbackChain == ["fal-ai/stable-audio-25/text-to-audio"])
        fallbackScore.duration = 200
        #expect(try AudioAI.preflight(fallbackScore).fallbackChain.isEmpty)

        var unknown = AudioAI.Request(kind: .sfx, prompt: "mystery")
        unknown.model = "fal-ai/mystery/audio"
        #expect(throws: ImageAIError.self) { try AudioAI.preflight(unknown) }
        unknown.advancedModel = true
        let advanced = try AudioAI.preflight(unknown)
        #expect(advanced.model == "fal-ai/mystery/audio" && advanced.submissionsAtMost == 1)
    }

    @Test func dryRunMakesNoNetworkOrApprovalCalls() throws {
        let tp = try TempProject("audio-dry", scenes: [Scene(id: "s", duration: 6)])
        defer { tp.remove() }
        AudioFalMock.submissions = []
        AudioFalMock.reject = []
        AudioFalMock.wav = try Self.wavData()
        let server = MCPServer(projectPath: tp.url.path)
        let recorder = ApprovalRecorder()
        server.authorization = AuthorizationPolicy(approve: { recorder.record($0) })
        server.audioProviderOverride = FalProvider(
            key: "k", session: Self.falSession(), base: URL(string: "https://queue.test")!)
        let out = try server.toolText(
            "sound_generate",
            [
                "kind": "music", "purpose": "score", "prompt": "sparse felt piano", "duration": 12,
                "scene": "s", "dryRun": true,
            ])
        #expect(out.contains("\"dryRun\":true"))
        #expect(out.contains("\"model\":\"fal-ai/elevenlabs/music\""))
        #expect(out.contains("\"normalizedSeconds\":12"))
        #expect(out.contains("\"submissionsAtMost\":1"))
        #expect(out.contains("\"fallbackChain\":[]"))
        #expect(out.contains("\"priceNote\":\"no list price in Arclight — see fal.ai pricing\""))
        #expect(out.contains("\"offlineFallback\":\"sound_phrase\""))
        #expect(out.contains("\"existingAsset\":null"))
        #expect(recorder.requests.isEmpty)
        #expect(AudioFalMock.submissions.isEmpty)
        #expect(AudioJobLedger.jobs(tp.store).isEmpty)
        #expect(!FileManager.default.fileExists(atPath: AudioJobLedger.url(tp.store).path))
        #expect(Self.assetFiles(tp.store).isEmpty)
        let fallback = try server.toolText(
            "sound_generate",
            [
                "kind": "music", "purpose": "score", "prompt": "sparse felt piano", "duration": 12,
                "scene": "s", "dryRun": true, "fallback": true,
            ])
        #expect(fallback.contains("\"submissionsAtMost\":2"))
        #expect(fallback.contains("\"fallbackChain\":[\"fal-ai/stable-audio-25/text-to-audio\"]"))
        #expect(recorder.requests.isEmpty && AudioFalMock.submissions.isEmpty)
        let clamped = try server.toolText(
            "sound_generate",
            ["kind": "sfx", "purpose": "effect", "prompt": "thunder", "duration": 40, "dryRun": true])
        #expect(clamped.contains("\"normalizedSeconds\":30"))
        #expect(clamped.contains("\"clampedFrom\":40"))
    }

    @Test func unknownModelRejectedUnlessAdvancedModel() throws {
        let tp = try TempProject("audio-model", scenes: [Scene(id: "s", duration: 6)])
        defer { tp.remove() }
        let server = MCPServer(projectPath: tp.url.path)
        let fake = FakeAudio(wav: try Self.wavData())
        server.audioProviderOverride = fake
        do {
            _ = try server.toolText(
                "sound_generate",
                ["prompt": "mystery", "model": "fal-ai/unknown/audio"])
            Issue.record("expected a non-catalog model to be rejected")
        } catch {
            let text = "\(error)"
            #expect(text.contains("catalog") && text.contains("advancedModel"))
            #expect(text.contains("offlineFallback") && text.contains("sound_phrase"))
        }
        #expect(fake.requests.isEmpty)
        let dry = try server.toolText(
            "sound_generate",
            [
                "prompt": "mystery", "model": "fal-ai/unknown/audio", "advancedModel": true, "dryRun": true,
            ])
        #expect(dry.contains("\"model\":\"fal-ai/unknown/audio\""))
        #expect(dry.contains("advancedModel"))
        #expect(fake.requests.isEmpty)
        _ = try server.toolText(
            "sound_generate",
            ["prompt": "mystery", "model": "fal-ai/unknown/audio", "advancedModel": true])
        #expect(fake.requests.count == 1)
        #expect(fake.requests.last?.model == "fal-ai/unknown/audio")
        #expect(fake.requests.last?.advancedModel == true)
    }

    @Test func dedupeReusesExistingAssetUnlessForced() throws {
        let tp = try TempProject("audio-dedupe", scenes: [Scene(id: "s", duration: 6)])
        defer { tp.remove() }
        let server = MCPServer(projectPath: tp.url.path)
        let fake = FakeAudio(wav: try Self.wavData())
        server.audioProviderOverride = fake
        let args: [String: JSONValue] = [
            "kind": "sfx", "prompt": "door creak", "duration": 1.5, "name": "creak",
        ]
        let first = try server.toolText("sound_generate", args)
        #expect(first.contains("asset creak.wav") && fake.requests.count == 1)
        #expect(Self.assetFiles(tp.store) == ["creak.wav"])
        let second = try server.toolText("sound_generate", args)
        #expect(second.contains("reused existing generation; no new charge"))
        #expect(fake.requests.count == 1)
        #expect(AudioJobLedger.jobs(tp.store).count == 1)
        #expect(Self.assetFiles(tp.store) == ["creak.wav"])
        var forced = args
        forced["force"] = true
        _ = try server.toolText("sound_generate", forced)
        #expect(fake.requests.count == 2)
        let jobs = AudioJobLedger.jobs(tp.store)
        #expect(jobs.count == 2)
        #expect(jobs[0].requestHash?.count == 64 && jobs[0].requestHash == jobs[1].requestHash)
        #expect(jobs[0].status == "ok" && jobs[0].intent == "effect" && jobs[0].requestedSeconds == 1.5)
        #expect(jobs[0].asset == "creak.wav" && jobs[1].asset == "creak-2.wav")
        let raw = try String(contentsOf: AudioJobLedger.url(tp.store), encoding: .utf8)
        #expect(!raw.contains("door creak") && !raw.contains("prompt"))
    }

    @Test func musicWithoutDurationCannotBillOver30Seconds() throws {
        let tp = try TempProject("audio-music", scenes: [Scene(id: "long", duration: 60)])
        defer { tp.remove() }
        let server = MCPServer(projectPath: tp.url.path)
        let fake = FakeAudio(wav: try Self.wavData())
        server.audioProviderOverride = fake
        let base: [String: JSONValue] = ["kind": "music", "prompt": "long score", "scene": "long"]
        do {
            _ = try server.toolText("sound_generate", base)
            Issue.record("expected an implicit 60s music request to be rejected")
        } catch {
            let text = "\(error)"
            #expect(text.contains("60") && text.contains("confirmSeconds"))
            #expect(text.contains("offlineFallback") && text.contains("sound_phrase"))
        }
        #expect(fake.requests.isEmpty && AudioJobLedger.jobs(tp.store).isEmpty)
        let dry = try server.toolText("sound_generate", base.merging(["dryRun": true]) { $1 })
        #expect(dry.contains("\"needsConfirmSeconds\":true"))
        #expect(dry.contains("60"))
        #expect(fake.requests.isEmpty)
        do {
            _ = try server.toolText("sound_generate", base.merging(["confirmSeconds": 30]) { $1 })
            Issue.record("expected confirmSeconds below the cue length to be rejected")
        } catch {
            #expect("\(error)".contains("confirmSeconds"))
        }
        #expect(fake.requests.isEmpty)
        _ = try server.toolText("sound_generate", base.merging(["confirmSeconds": 60]) { $1 })
        #expect(fake.requests.last?.duration == 60)
        _ = try server.toolText(
            "sound_generate",
            ["kind": "music", "prompt": "short cue", "scene": "long", "duration": 12])
        #expect(fake.requests.last?.duration == 12)
        let jobs = AudioJobLedger.jobs(tp.store)
        #expect(jobs.count == 2 && jobs[0].requestedSeconds == 60 && jobs[0].intent == "score")
    }

    @Test func approvalDetailIncludesPurposeSecondsAndSubmissions() throws {
        let tp = try TempProject("audio-approval", scenes: [Scene(id: "s", duration: 6)])
        defer { tp.remove() }
        AudioFalMock.submissions = []
        AudioFalMock.reject = []
        AudioFalMock.wav = try Self.wavData()
        let server = MCPServer(projectPath: tp.url.path)
        let recorder = ApprovalRecorder()
        server.authorization = AuthorizationPolicy(approve: { recorder.record($0) })
        var fal = FalProvider(key: "k", session: Self.falSession(), base: URL(string: "https://queue.test")!)
        fal.poll = 0.01
        server.audioProviderOverride = fal
        _ = try server.toolText(
            "sound_generate",
            ["kind": "music", "purpose": "score", "prompt": "felt piano", "duration": 12, "scene": "s"])
        #expect(recorder.requests.count == 1)
        let first = try #require(recorder.requests.first)
        #expect(first.capability == .paid && first.operation == "sound_generate")
        #expect(first.detail.contains("purpose score"))
        #expect(first.detail.contains("12s"))
        #expect(first.detail.contains("up to 1 paid submission"))
        #expect(first.detail.contains("no fallback"))
        #expect(first.detail.contains("ElevenLabs Music"))
        #expect(AudioFalMock.submissions == ["fal-ai/elevenlabs/music"])
        let recorder2 = ApprovalRecorder()
        server.authorization = AuthorizationPolicy(approve: { recorder2.record($0) })
        _ = try server.toolText(
            "sound_generate",
            [
                "kind": "music", "purpose": "score", "prompt": "low strings", "duration": 12, "scene": "s",
                "fallback": true,
            ])
        #expect(recorder2.requests.count == 1)
        let second = try #require(recorder2.requests.first)
        #expect(second.detail.contains("up to 2 paid submission"))
        #expect(second.detail.contains("fal-ai/stable-audio-25/text-to-audio"))
    }
}
