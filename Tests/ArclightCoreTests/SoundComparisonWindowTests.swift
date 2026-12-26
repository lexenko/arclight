import Foundation
import Testing

@testable import ArclightCore
@testable import ArclightEditor

@Suite(.serialized) struct SoundComparisonWindowTests {
    private func writeSignal(_ assets: URL) throws {
        let samples = (0..<96000).map { Float(sin(Double($0) * .pi / 2)) * 0.25 }
        try SceneMix.write(Stereo(l: samples, r: samples), to: assets.appendingPathComponent("signal.wav"))
    }

    @Test func fractionalFrameWindowsMatchMasteredSamples() throws {
        let box = try TempProject()
        defer { box.remove() }
        let assets = box.store.assetsURL
        try writeSignal(assets)
        var scene = Scene(id: "selection", duration: 2)
        var signal = AudioRef(src: "signal.wav")
        signal.offset = 0.3 / Stereo.rate
        scene.sounds = [signal]
        let full = SceneMix.master(SceneMix.render(scene, assets: assets).mix)
        for duration in [2.0, 3600.0] {
            scene.duration = duration
            let shift = duration == 2 ? 0.0 : 3300.0
            scene.sounds?[0].offset = shift + 0.3 / Stereo.rate
            for frame in [30, 31] {
                let lo = Double(frame) * 1001 / 30000
                let hi = Double(frame + 1) * 1001 / 30000
                let start = Int((lo * Stereo.rate).rounded())
                let end = Int((hi * Stereo.rate).rounded())
                let actual = SoundCompareMix.renderWindow(scene, assets: assets, range: (shift + lo)...(shift + hi))
                    .audio
                let error = zip(actual.l, full.l[start..<end]).map { abs($0 - $1) }.max() ?? 1
                #expect(actual.count == end - start)
                #expect(error < 0.000001)
            }
        }
    }

    @Test func comparisonMeasuresTheSameWindowAfterExtendingScene() throws {
        let box = try TempProject()
        defer { box.remove() }
        let assets = box.store.assetsURL
        try writeSignal(assets)
        var scene = Scene(id: "extension", duration: 2)
        scene.sounds = [AudioRef(src: "signal.wav")]
        let b = SoundStudioComparison.renderSide(scene, assets: assets, range: 1...2).audio
        scene.duration = 1.2
        let a = SoundStudioComparison.renderSide(scene, assets: assets, range: 1...2).audio
        let full = SceneMix.master(SceneMix.render(scene, assets: assets).mix)
        var expected = Stereo(count: 48000)
        expected.l.replaceSubrange(0..<9600, with: full.l.dropFirst(48000))
        expected.r.replaceSubrange(0..<9600, with: full.r.dropFirst(48000))
        #expect(a == expected)
        #expect(b.count == a.count)
        let match = SoundCompareMix.matchGains(a: a, b: b)
        guard case .matched = match.status else { Issue.record("Expected integrated one-second match"); return }
        #expect(abs(match.gainB - 0.61237) < 0.001)
    }

    @Test func selectionBeyondSnapshotDoesNotExtendLoopOrClaimAMatch() throws {
        let box = try TempProject()
        defer { box.remove() }
        let assets = box.store.assetsURL
        try writeSignal(assets)
        var scene = Scene(id: "loop", duration: 2)
        var loop = AudioRef(src: "signal.wav")
        loop.loop = true
        scene.sounds = [loop]
        let range = 3300.0...3300.1
        let a = SoundStudioComparison.renderSide(scene, assets: assets, range: range).audio
        scene.duration = 3600
        let b = SoundStudioComparison.renderSide(scene, assets: assets, range: range).audio
        #expect(a.count == 4800)
        #expect(a == Stereo(count: 4800))
        #expect(b.count == a.count)
        #expect(b.peak > 0.1)
        #expect(!SoundCompareMix.matchGains(a: a, b: b).status.isMatched)
    }
}
