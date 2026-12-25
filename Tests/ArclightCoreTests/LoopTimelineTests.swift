import Foundation
import Testing

@testable import ArclightCore
@testable import ArclightEditor

struct LoopTimelineTests {
    @Test func leadingAndTrailingTrimKeepTheLoopPlayable() {
        var ref = AudioRef(src: "rain.wav")
        ref.loop = true
        ref.trim = 0.25
        ref.offset = 1
        func clip() -> AudioClip { AudioClip(ref, fileDuration: 1, sceneDuration: 12) }
        #expect(clip().end == 12)
        ref.trimEdge(of: clip(), leading: true, to: 5, fps: 24)
        #expect(ref.trim == 0.25)
        #expect(ref.length == nil)
        #expect(clip().start == 5 && clip().end == 12)
        ref.trimEdge(of: clip(), leading: false, to: 10, fps: 24)
        #expect(ref.length == 5)
        ref.trimEdge(of: clip(), leading: true, to: 7, fps: 24)
        #expect(clip().end == 10)
        #expect(ref.length == 3)
        #expect(ref.trim == 0.25)
    }

    @Test func waveformRepeatsAtTheMixerClockIncludingTheTail() throws {
        var ref = AudioRef(src: "wind.wav")
        ref.offset = -1.0
        ref.loop = true
        ref.trim = 0.25
        ref.loopFade = 0.25
        let clip = AudioClip(ref, fileDuration: 1, sceneDuration: 10)
        let peaks: [Float] = [1, 0.25, 0.5, 0.75]
        let samples = peaks.flatMap { Array(repeating: $0, count: 12_000) }
        let stereo = Stereo(l: samples, r: samples)
        for time in [0.125, 0.375, 2.125, 2.375, 9.125] {
            let rendered = AudioClip.sampleLooped(
                stereo, trimSamples: 12_000, sampleIndex: Int((time + 1) * Stereo.rate), fadeSamples: 12_000)
            #expect(clip.waveformPeak(peaks, from: time - 0.001, to: time + 0.001) == rendered.l)
        }
        let overlap = try #require(clip.loopPosition(at: 0.125))
        #expect(overlap.head == 0.375)
        #expect(overlap.tail == 0.875)
        #expect(clip.waveformPeak(peaks, from: 10, to: 11) == 0)
    }

    @Test func zeroFadeWrapsAndOversizedFadeIsClamped() throws {
        var ref = AudioRef(src: "hit.wav")
        ref.loop = true
        ref.loopFade = 0
        let hard = AudioClip(ref, fileDuration: 1, sceneDuration: 5)
        #expect(hard.waveformPeak([0.25, 1], from: 2.1, to: 2.2) == 0.25)
        ref.loopFade = 4
        let soft = AudioClip(ref, fileDuration: 1, sceneDuration: 5)
        let overlap = try #require(soft.loopPosition(at: 2.25))
        #expect(overlap.head == 0.25 && overlap.tail == 0.75)
    }
}
