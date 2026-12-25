import Foundation
import Testing

@testable import ArclightCore

struct ScorePassageTests {
    private func scene(_ times: [Double]) -> Scene {
        var scene = Scene(id: "s", duration: 14)
        scene.nodes = times.enumerated().map { i, t in
            var n = Node(id: "n\(i)", type: "shape")
            n.start = t
            return n
        }
        return scene
    }

    @Test func layersAreNotEvents() {
        let sc = scene([0, 1, 1, 1.01, 1.02, 2, 3, 4])
        let entries = ScorePassage.entrances(sc, fps: 30)
        #expect(entries.count == 5)
        #expect(ScorePassage.burst(entries) == nil)
        #expect(ScorePassage.burst([1.7, 1.9, 2.1, 2.25, 2.45, 7]) == 1.7)
    }

    @Test func separateScoreFromFoleyAndInspectTheRelease() throws {
        let sc = scene([3, 3.2, 3.4, 3.7, 4.1])
        var music = AudioRef(src: "a.wav")
        music.role = "music"
        music.phrase = SoundPhrase(voice: "felt", bpm: 120, notes: [[0, 55, -20], [0, 60, -18], [1, 62, -19]])
        music.offset = 3
        let audio = Stereo(
            l: Array(repeating: 0.25, count: Int(Stereo.rate)), r: Array(repeating: 0.25, count: Int(Stereo.rate)))
        var stem = try #require(SceneMix.stem(music, file: audio, duration: 14))
        var mix = SceneMix.Rendered(stems: [stem], mix: audio, missing: [])
        let report = try #require(ScorePassage.review(sc, fps: 30, rendered: mix))
        #expect(report.sampleTimes.count == 9)
        #expect(report.sampleTimes.last == 6.766666666666667)
        #expect(report.text.contains("1.00–7.00s"))
        #expect(report.text.contains("entrances 0/0/4/1"))
        #expect(report.text.contains("written note starts 0/0/2/0"))
        #expect(report.text.contains("8.00–14.00s"))
        #expect(report.text.contains("silent/silent/-12/silent"))
        stem.ref.phrase = nil
        mix.stems = [stem]
        let recorded = try #require(ScorePassage.review(sc, fps: 30, rendered: mix))
        #expect(!recorded.text.contains("written note starts"))
        stem.ref.role = "sfx"
        mix.stems = [stem]
        #expect(ScorePassage.review(sc, fps: 30, rendered: mix) == nil)
    }
}
