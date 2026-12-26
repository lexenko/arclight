import Foundation
import Testing

@testable import ArclightCore

struct StereoMixingTests {
    @Test func summingClipsBothEndsAndPreservesChannelOrder() {
        var mix = Stereo(count: 4)
        let source = Stereo(l: [1, 2, 3], r: [4, 5, 6])
        mix.add(source, at: -1)
        mix.add(source, at: 2, gain: 0.5)
        mix.add(source, at: 1)
        mix.add(source, at: -3)
        mix.add(source, at: 4)
        mix.add(Stereo(count: 0))
        #expect(mix == Stereo(l: [2, 4, 2.5, 4], r: [5, 10, 7, 8.5]))
        #expect(mix.slice(-2..<2) == Stereo(l: [2, 4], r: [5, 10]))
        #expect(mix.slice(4..<6).count == 0)
        #expect(source.resized(to: 2) == Stereo(l: [1, 2], r: [4, 5]))
        #expect(source.resized(to: 4) == Stereo(l: [1, 2, 3, 0], r: [4, 5, 6, 0]))
    }

    @Test func applyingGainKeepsSharedBuffersIndependentAndSupportsEmptyAudio() {
        let mono: [Float] = [-0.4, 0.1, 0.3, -1, 0, 0.001, 0.234]
        let source = Stereo(l: mono, r: mono)
        for gain: Float in [-1, 0, 0.032, 1, 1.37] {
            var mix = source
            mix.applyGain(gain)
            #expect(mix.l == mono.map { $0 * gain })
            #expect(mix.r == mix.l)
            #expect(source.l == mono && source.r == mono)
        }
        var empty = Stereo(count: 0)
        empty.applyGain(0.5)
        #expect(empty.count == 0)
    }

    @Test func joinedOffsetsUseAbsoluteVideoFrameBoundaries() throws {
        let timeline = try ProjectSound.SampleTimeline(counts: [1, 1, 1, 1], fps: 30_000 / 1001)
        #expect(timeline.offsets == [0, 1602, 3203, 4805])
        #expect(timeline.count == 6406)
        #expect(throws: ModelError.self) { try ProjectSound.SampleTimeline(counts: [1, -1], fps: 30) }
        #expect(throws: ModelError.self) { try ProjectSound.SampleTimeline(counts: [1], fps: .nan) }
    }

    @Test func projectAndSceneMatchForTrimmedLoopAndOneShot() throws {
        let project = try TempProject("clip-placement")
        defer { project.remove() }
        let assets = project.store.assetsURL
        let url = assets.appendingPathComponent("test.wav")
        try tone(url, seconds: 0.25, amplitude: { t in 0.1 + t / 4 })
        let file = try Stereo.read(url)
        for loop in [true, false] {
            var ref = AudioRef(src: "test.wav")
            ref.id = "bed"
            ref.role = "ambience"
            ref.offset = -0.021
            ref.trim = 0.032
            ref.fadeIn = 0.07
            ref.fadeOut = 0.12
            ref.gain = 0.35
            ref.pan = -0.24
            ref.loop = loop
            ref.loopFade = 0.02
            ref.length = 0.86
            var metadata = Project(name: "playback")
            metadata.soundtrack = [ref]
            let scene = Scene(id: "one", duration: 1)
            let mix = try #require(
                try ProjectSound.exportMix(
                    scenes: [scene], counts: [30], fps: 30, project: metadata, assets: assets))
            let stem = try #require(SceneMix.stem(ref, file: file, duration: scene.duration))
            #expect(stem.start == 0)
            #expect(stem.audio.peak > 0.01)
            #expect(mix == stem.audio.resized(to: mix.count))
        }
    }
}
