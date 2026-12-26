import Foundation
import Testing

@testable import ArclightCore

@Suite(.serialized) struct AudioFileCacheTests {
    @Test func preservedTimestampInvalidatesEffectsLoudnessAndPeaksAfterReplacement() throws {
        let project = try TempProject("audio-revision")
        defer { project.remove() }
        let source = project.url.appendingPathComponent("source.wav")
        let timestamp = Date(timeIntervalSince1970: 1_700_000_000)
        func install(_ gain: Float) throws {
            let samples = (0..<48000).map { gain * Float(sin(Double($0) * 0.047)) }
            try FileInstall.replace(source, fileExtension: "wav") { stage in
                try SceneMix.write(Stereo(l: samples, r: samples), to: stage)
                try FileManager.default.setAttributes([.modificationDate: timestamp], ofItemAtPath: stage.path)
            }
        }
        var ref = AudioRef(src: source.lastPathComponent)
        ref.reverse = true
        let fx = try #require(ClipFX(ref))
        try install(0.1)
        let stamp = FileStamp.of(source.path)
        let quiet = try #require(fx.processed(source))
        defer { try? FileManager.default.removeItem(at: quiet) }
        let quietLevel = try #require(Loudness.integrated(file: source))
        #expect(SceneAudio.peaks(source, buckets: 7).count == 7)
        let quietPeak = try #require(SceneAudio.peaks(source, buckets: 3).max())
        try install(0.6)
        #expect(FileStamp.of(source.path) == stamp)
        let loud = try #require(fx.processed(source))
        defer { try? FileManager.default.removeItem(at: loud) }
        #expect(loud != quiet)
        let loudLevel = try #require(Loudness.integrated(file: source))
        let loudPeak = try #require(SceneAudio.peaks(source, buckets: 3).max())
        #expect(loudLevel > quietLevel + 14)
        #expect(loudPeak > quietPeak * 5)
    }

    @Test func missesAndReplacementsDuringDecodingAreNotMemoized() throws {
        let project = try TempProject("analysis-cache")
        defer { project.remove() }
        let file = project.url.appendingPathComponent("temporary.wav")
        let cache = AudioAnalysisCache<Int>()
        #expect(cache.value(for: file) { 1 } == nil)
        try Data([1]).write(to: file)
        #expect(cache.value(for: file) { nil } == nil)
        let old = cache.value(for: file) {
            // Reentrant lookup also checks that the decoder is outside the cache lock.
            #expect(cache.value(for: file, buckets: 3) { 3 } == 3)
            do { try Data([2]).write(to: file, options: .atomic) } catch { Issue.record(error) }
            return 1
        }
        #expect(old == 1)
        #expect(cache.value(for: file) { 2 } == 2)
        #expect(cache.value(for: file) { 42 } == 2)
        #expect(cache.value(for: file, buckets: 3) { 4 } == 4)
    }
}
