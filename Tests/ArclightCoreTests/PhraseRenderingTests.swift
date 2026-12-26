import Foundation
import Testing

@testable import ArclightCore

@Suite struct PhraseRenderingTests {
    @Test func gainCurveHoldsEndpointsAndInterpolatesBothChannels() {
        let unit = 1 / Stereo.rate
        var signal = Stereo(l: Array(repeating: 1, count: 8), r: Array(repeating: -0.5, count: 8))
        let original = signal
        signal.applyDynamics([])
        #expect(signal == original)
        signal.applyDynamics([(unit, 1), (3 * unit, 0), (5 * unit, 2)])
        #expect(signal.l == [1, 1, 0.5, 0, 1, 2, 2, 2])
        #expect(signal.r == [-0.5, -0.5, -0.25, 0, -0.5, -1, -1, -1])
    }

    @Test func invalidLaterPitchIsReportedBeforeOpeningAnySampleFile() {
        let phrase = SoundPhrase(
            sample: "unavailable.wav", slice: [0, 0, 0.5], notes: [[0, 0, -12], [0.5, 25, -16]])
        do {
            _ = try phrase.render(resolvedSample: URL(fileURLWithPath: "/nonexistent/sample.wav"), available: 1)
            Issue.record("Out-of-range sample tuning should be rejected")
        } catch {
            #expect(String(describing: error).hasPrefix("sample note 2, pitch 25 is out of range."))
        }
    }

    @Test func shortTranspositionDoesNotTruncateNextUseOfTheSameSample() throws {
        let project = try TempProject("gated-sample")
        defer { project.remove() }
        let url = project.store.assetsURL.appendingPathComponent("test.wav")
        try tone(url, seconds: 1)
        let longer = [0.25, 12.0, -15.0, 0.4]
        func play(_ notes: [[Double]]) throws -> Stereo {
            try SoundPhrase(sample: "test.wav", slice: [0, 0, 1], notes: notes)
                .render(resolvedSample: url, available: 1)
        }
        let both = try play([[0, 12, -12, 0.02], longer])
        let single = try play([longer])
        let start = Int(0.25 * Stereo.rate)
        try #require(both.count == Int(0.65 * Stereo.rate))
        #expect(both.l[start...].elementsEqual(single.l[start...]))
        #expect(both.r[start...].elementsEqual(single.r[start...]))
    }
}
