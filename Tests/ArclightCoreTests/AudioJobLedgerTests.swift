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
    }
}
