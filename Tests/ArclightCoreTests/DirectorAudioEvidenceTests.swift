import Foundation
import Testing

@testable import ArclightCore

struct DirectorAudioEvidenceTests {
    private func music(_ id: String, _ src: String = "music.wav", at offset: Double = 0) -> AudioRef {
        var ref = AudioRef(src: src)
        ref.id = id
        ref.role = "music"
        ref.offset = offset
        return ref
    }

    private func writeFiles(_ store: ProjectStore) throws {
        let silence = Stereo(count: Int(Stereo.rate))
        try SceneMix.write(silence, to: store.assetsURL.appendingPathComponent("silence.wav"))
        var sound = silence
        for i in sound.l.indices {
            sound.l[i] = Float(i) / Float(sound.count) * 0.5
            sound.r[i] = sound.l[i]
        }
        try SceneMix.write(sound, to: store.assetsURL.appendingPathComponent("music.wav"))
    }

    @Test func outsideMissingZeroAndSilentTracksDoNotFulfillMusic() throws {
        let first = Scene(id: "first", duration: 1)
        var scene = Scene(id: "review", duration: 1)
        var zero = music("zero")
        zero.gain = 0
        scene.sounds = [zero, music("empty", "silence.wav"), music("missing", "missing.wav")]
        let box = try TempProject(scenes: [first, scene])
        defer { box.remove() }
        try writeFiles(box.store)
        var project = box.store.project
        project.soundtrack = [
            music("earlier"), music("later", at: 2), music("missing-project", "missing.wav", at: 1),
            music("silent-project", "silence.wav", at: 1),
        ]
        try box.store.update(project: project)
        let evidence = try DirectorReview.renderEvidence(
            sceneID: scene.id, project: box.url, directory: box.url, request: DirectorRequest(brief: "Add music"))
        #expect(!evidence.audioState.hasMusic)
        #expect(evidence.audioState.clipCount == 0)
        #expect(evidence.stems.isEmpty)
        #expect(evidence.mixReportText.contains("missing.wav"))
    }

    @Test func soundtrackCuesMatchJoinedFrameClockAndKeepCrossCutFades() throws {
        var first = Scene(id: "first", duration: 0.99)
        first.fps = 24
        let scene = Scene(id: "review", duration: 1)
        let box = try TempProject(scenes: [first, scene])
        defer { box.remove() }
        try writeFiles(box.store)
        var project = box.store.project
        var carry = music("carry", at: 0.5)
        carry.fadeIn = 0.8
        let late = music("late", at: 1.75)
        project.soundtrack = [carry, late]
        try box.store.update(project: project)
        let audio = try DirectorReview.reviewAudio(scene: scene, store: box.store)
        let rendered = try #require(audio.rendered)
        #expect(audio.stems.map(\.from) == [0, 0.75])
        #expect(audio.stems.map(\.to) == [0.5, 1])
        #expect(rendered.stems.map(\.start) == [0, 36_000])
        let joined = try #require(
            try ProjectSound.checkedMix(
                scenes: [first, scene], counts: [24, 24], fps: 24, project: project, assets: box.store.assetsURL))
        for i in [0, 6000, 23_999, 32_000, 39_000] {
            #expect(abs(rendered.mix.l[i] - joined.l[48_000 + i]) < 0.00001)
        }
    }

    @Test func longScenesVerifyLateCuesWithoutAllocatingTheFullProject() throws {
        let scene = Scene(id: "review", duration: 3600)
        let box = try TempProject(scenes: [scene])
        defer { box.remove() }
        try writeFiles(box.store)
        var project = box.store.project
        project.soundtrack = [music("late", at: 3599.5), music("silent", "silence.wav", at: 3599)]
        try box.store.update(project: project)
        let audio = try DirectorReview.reviewAudio(scene: scene, store: box.store)
        #expect(audio.rendered == nil)
        #expect(audio.stems.map(\.id) == ["late"])
        #expect(audio.stems.first?.from == 3599.5)
        #expect(audio.stems.first?.to == 3600)
    }

    @Test func longLoopCrossesSourceBoundaryOnJoinedClock() throws {
        var first = Scene(id: "first", duration: 180.75)
        first.fps = 24
        let scene = Scene(id: "review", duration: 1)
        let box = try TempProject(scenes: [first, scene])
        defer { box.remove() }
        var samples = [Float](repeating: 0, count: 181 * 8000)
        for i in samples.indices.prefix(8000) { samples[i] = 0.5 }
        for i in samples.indices.suffix(8000) { samples[i] = 0.25 }
        try AudioFiles.writeWAV(samples, sampleRate: 8000, to: box.store.assetsURL.appendingPathComponent("music.wav"))
        var project = box.store.project
        var loop = music("loop")
        loop.loop = true
        loop.loopFade = 0.25
        loop.gain = 1
        project.soundtrack = [loop]
        try box.store.update(project: project)
        let audio = try DirectorReview.reviewAudio(scene: scene, store: box.store)
        let rendered = try #require(audio.rendered)
        #expect(abs(rendered.mix.l[6000] - Float(0.75 / sqrt(2.0))) < 0.005)
        #expect(abs(rendered.mix.l[24000] - 0.5) < 0.005)
    }
}
