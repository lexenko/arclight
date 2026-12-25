import Foundation
import Testing

@testable import ArclightCore
@testable import ArclightMCP

private struct LedgerAudio: AudioProvider {
    let wav: Data
    func audio(_ r: AudioAI.Request) async throws -> GeneratedAudio {
        GeneratedAudio(
            data: wav, model: AudioCatalog.models(r.kind)[0].id, failed: ["fal-ai/old: HTTP 422 bad input"])
    }
}

private struct BrokenAudio: AudioProvider {
    func audio(_ r: AudioAI.Request) async throws -> GeneratedAudio {
        throw ImageAIError.failed("no audio model to try")
    }
}

private struct CannedAudio: AudioProvider {
    let data: Data
    let model: String
    func audio(_ r: AudioAI.Request) async throws -> GeneratedAudio {
        GeneratedAudio(data: data, model: model)
    }
}

@Suite(.serialized) struct AudioJobLedgerTests {
    static func run(_ server: MCPServer, _ name: String, _ a: [String: JSONValue]) throws -> String {
        guard let tool = server.tools.first(where: { $0.name == name }) else { throw ToolError("no tool \(name)") }
        return try tool.run(a).compactMap { $0.object?["text"]?.string }.joined(separator: "\n")
    }

    @Test func successfulJobsRecordMetadataWithoutPromptsOrErrors() throws {
        let tp = try TempProject("audio-ledger", scenes: [Scene(id: "s", duration: 6)])
        defer { tp.remove() }
        let server = MCPServer(projectPath: tp.url.path)
        server.audioProviderOverride = LedgerAudio(wav: try AudioAITests.wavData())
        _ = try Self.run(server, "sound_generate", ["kind": "sfx", "prompt": "secret door creak", "name": "creak"])
        _ = try Self.run(server, "voice_generate", ["text": "private words", "engine": "fal"])
        let jobs = AudioJobLedger.jobs(tp.store)
        #expect(jobs.count == 2)
        #expect(jobs[0].kind == "sfx" && jobs[0].model == AudioCatalog.models(.sfx)[0].id)
        #expect(jobs[0].asset == "creak.wav" && jobs[0].duration > 0)
        #expect(jobs[0].price == nil && jobs[0].priceNote.contains("fal.ai"))
        #expect(jobs[0].fallbacks == ["fal-ai/old"])
        #expect(jobs[1].kind == "voice" && jobs[1].model == AudioCatalog.models(.voice)[0].id)
        let raw = try String(contentsOf: AudioJobLedger.url(tp.store), encoding: .utf8)
        #expect(!raw.contains("secret door creak") && !raw.contains("private words"))
        #expect(!raw.contains("prompt") && !raw.contains("HTTP 422") && !raw.contains("bad input"))
    }

    @Test func failedJobsAreNotRecorded() throws {
        let tp = try TempProject("audio-ledger-fail")
        defer { tp.remove() }
        let server = MCPServer(projectPath: tp.url.path)
        server.audioProviderOverride = BrokenAudio()
        #expect(throws: (any Error).self) {
            try Self.run(server, "sound_generate", ["prompt": "anything"])
        }
        #expect(AudioJobLedger.jobs(tp.store).isEmpty)
        #expect(!FileManager.default.fileExists(atPath: AudioJobLedger.url(tp.store).path))
    }

    @Test func summaryToolIsReadOnlyAndTruthfulAboutPrices() throws {
        let tp = try TempProject("audio-ledger-summary")
        defer { tp.remove() }
        let server = MCPServer(projectPath: tp.url.path)
        let tool = try #require(server.tools.first { $0.name == "audio_jobs" })
        #expect(tool.readOnly)
        #expect(try Self.run(server, "audio_jobs", [:]).contains("no audio jobs recorded"))
        server.audioProviderOverride = LedgerAudio(wav: try AudioAITests.wavData())
        _ = try Self.run(server, "sound_generate", ["kind": "music", "prompt": "lofi", "name": "bed"])
        let out = try Self.run(server, "audio_jobs", [:])
        #expect(out.contains("1 audio job(s)") && out.contains(AudioCatalog.models(.music)[0].id))
        #expect(out.contains("no list prices in Arclight") && out.contains("bed.wav"))
        #expect(!out.contains("lofi"))
    }

    @Test func priceInfoUsesOnlyPricesAlreadyListed() {
        #expect(AudioCatalog.priceInfo("fal-ai/z-image/turbo").price == 0.005)
        #expect(AudioCatalog.priceInfo("fal-ai/z-image/turbo").note == "$0.005")
        #expect(AudioCatalog.priceInfo("elevenlabs/sound-effects/v3").price == nil)
        #expect(AudioCatalog.priceInfo("unknown/model").note.contains("fal.ai"))
    }

    @Test func ledgerSummariesAddKnownPricesWithoutInventingAny() throws {
        let tp = try TempProject("audio-ledger-mixed")
        defer { tp.remove() }
        AudioJobLedger.record(
            AudioJob(
                time: Timestamp.string(), kind: "sfx", model: "elevenlabs/sound-effects/v3", asset: "a.wav",
                duration: 1, price: nil, priceNote: "no list price in Arclight — see fal.ai pricing", fallbacks: []),
            in: tp.store)
        AudioJobLedger.record(
            AudioJob(
                time: Timestamp.string(), kind: "sfx", model: "fal-ai/z-image/turbo", asset: "b.wav",
                duration: 2, price: 0.005, priceNote: "$0.005", fallbacks: []),
            in: tp.store)
        let out = AudioJobLedger.summary(tp.store)
        #expect(out.contains("2 audio job(s), 3s total"))
        #expect(out.contains("$0.005 for 1 job(s)") && out.contains("1 job(s) have no list price"))
        #expect(out.contains("ok 2, rejected 0") && out.contains("requested 3s"))
    }

    static func assetFiles(_ store: ProjectStore) -> [String] {
        ((try? FileManager.default.contentsOfDirectory(atPath: store.assetsURL.path)) ?? []).sorted()
    }

    @Test func silentGeneratedAudioRejectedWithoutWritingOrPlacing() throws {
        let tp = try TempProject("audio-silent", scenes: [Scene(id: "s", duration: 6)])
        defer { tp.remove() }
        let server = MCPServer(projectPath: tp.url.path)
        server.audioProviderOverride = CannedAudio(
            data: try AudioAITests.silentWAV(), model: "elevenlabs/sound-effects/v3")
        do {
            _ = try Self.run(
                server, "sound_generate",
                ["kind": "sfx", "prompt": "silent hum", "duration": 2, "scene": "s", "role": "sfx"])
            Issue.record("expected silent generated audio to be rejected")
        } catch {
            let text = "\(error)"
            #expect(text.contains("rejected_silent"))
            #expect(text.contains("offlineFallback") && text.contains("sound_phrase"))
            #expect(text.contains("Nothing was saved or placed"))
        }
        #expect(Self.assetFiles(tp.store).isEmpty)
        try tp.store.reload()
        let scene = try tp.store.scene("s")
        #expect(scene.sounds == nil && scene.audio == nil)
        let jobs = AudioJobLedger.jobs(tp.store)
        #expect(jobs.count == 1)
        let job = try #require(jobs.first)
        #expect(job.status == "rejected_silent" && job.asset.isEmpty)
        #expect(job.intent == "effect" && job.requestedSeconds == 2)
        #expect(job.requestHash?.count == 64)
        #expect((job.measuredLUFS ?? 0) <= -50 && (job.measuredPeak ?? 0) <= -40)
        let raw = try String(contentsOf: AudioJobLedger.url(tp.store), encoding: .utf8)
        #expect(!raw.contains("silent hum") && !raw.contains("prompt"))
        let out = try Self.run(server, "audio_jobs", [:])
        #expect(out.contains("1 audio job(s)") && out.contains("ok 0, rejected 1"))
        #expect(out.contains("requested 2s") && !out.contains("silent hum"))
    }

    @Test func corruptGeneratedAudioRejectedInvalid() throws {
        let tp = try TempProject("audio-corrupt", scenes: [Scene(id: "s", duration: 6)])
        defer { tp.remove() }
        let server = MCPServer(projectPath: tp.url.path)
        server.audioProviderOverride = CannedAudio(
            data: Data("OggS not a playable WAV".utf8), model: "elevenlabs/sound-effects/v3")
        do {
            _ = try Self.run(
                server, "sound_generate",
                ["kind": "sfx", "prompt": "bad bytes", "duration": 3, "scene": "s"])
            Issue.record("expected corrupt generated audio to be rejected")
        } catch {
            let text = "\(error)"
            #expect(text.contains("rejected_invalid"))
            #expect(text.contains("offlineFallback") && text.contains("sound_phrase"))
        }
        #expect(Self.assetFiles(tp.store).isEmpty)
        try tp.store.reload()
        let scene = try tp.store.scene("s")
        #expect(scene.sounds == nil && scene.audio == nil)
        let jobs = AudioJobLedger.jobs(tp.store)
        #expect(jobs.count == 1)
        let job = try #require(jobs.first)
        #expect(job.status == "rejected_invalid" && job.asset.isEmpty)
        #expect(job.requestedSeconds == 3 && job.requestHash?.count == 64)
        let raw = try String(contentsOf: AudioJobLedger.url(tp.store), encoding: .utf8)
        #expect(!raw.contains("bad bytes") && !raw.contains("prompt"))
        let out = AudioJobLedger.summary(tp.store)
        #expect(out.contains("ok 0, rejected 1") && out.contains("requested 3s"))
    }

    @Test func legacyLedgerEntriesDecodeAndSummaryCountsStatuses() throws {
        let tp = try TempProject("audio-legacy")
        defer { tp.remove() }
        let url = AudioJobLedger.url(tp.store)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let legacy =
            #"{"time":"2026-01-01T00:00:00Z","kind":"sfx","model":"elevenlabs/sound-effects/v3","asset":"old.wav","duration":1.5,"priceNote":"no list price in Arclight — see fal.ai pricing","fallbacks":["fal-ai/old"]}"#
            + "\n"
        try Data(legacy.utf8).write(to: url)
        let jobs = AudioJobLedger.jobs(tp.store)
        #expect(jobs.count == 1)
        let old = try #require(jobs.first)
        #expect(old.status == nil && old.effectiveStatus == "ok")
        #expect(old.intent == nil && old.requestedSeconds == nil && old.measuredLUFS == nil && old.measuredPeak == nil)
        #expect(old.requestHash == nil && old.price == nil && old.asset == "old.wav")
        let legacySummary = AudioJobLedger.summary(tp.store)
        #expect(legacySummary.contains("1 audio job(s), 1.5s total"))
        #expect(legacySummary.contains("ok 1, rejected 0") && legacySummary.contains("requested 1.5s"))
        AudioJobLedger.record(
            AudioJob(
                time: Timestamp.string(), kind: "sfx", model: "elevenlabs/sound-effects/v3", asset: "",
                duration: 0.5, price: nil, priceNote: "no list price in Arclight — see fal.ai pricing", fallbacks: [],
                status: "rejected_silent", intent: "effect", requestedSeconds: 4, measuredLUFS: -120,
                measuredPeak: -120, requestHash: String(repeating: "a", count: 64)),
            in: tp.store)
        let mixed = AudioJobLedger.summary(tp.store)
        #expect(mixed.contains("2 audio job(s), 2s total"))
        #expect(mixed.contains("ok 1, rejected 1") && mixed.contains("requested 5.5s"))
        #expect(!mixed.contains("prompt"))
    }
}
