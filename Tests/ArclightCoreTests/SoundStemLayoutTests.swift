import Foundation
import Testing

@testable import ArclightCore
@testable import ArclightEditor

@MainActor @Suite(.serialized)
struct SoundStemLayoutTests {
    @Test func voiceRangeFollowsLengthChangesAndUndo() throws {
        var scene = Scene(id: "voice", duration: 4)
        scene.audio = AudioRef(src: "voice.wav")
        let (doc, project) = try makeDoc(scene: scene)
        defer { project.remove() }
        try tone(project.store.assetsURL.appendingPathComponent("voice.wav"))
        let original = doc.soundStemLayout().speech
        #expect(original == [0...2])
        doc.editSoundClip(.reference) { $0.length = 0.75 }
        #expect(doc.soundStemLayout().speech == [0...0.75])
        doc.undo()
        #expect(doc.soundStemLayout().speech == original)
    }

    @Test func replacingAnAssetAtTheSameTimestampRefreshesTheRowDuration() throws {
        let project = try TempProject("peaks")
        defer { project.remove() }
        let asset = project.store.assetsURL.appendingPathComponent("bed.wav")
        let audio = AudioFileCache()
        func install(seconds: Double) throws {
            try FileInstall.replace(asset, fileExtension: "wav") { stage in
                try tone(stage, seconds: seconds)
                try FileManager.default.setAttributes(
                    [.modificationDate: Date(timeIntervalSince1970: 1_700_000_000)], ofItemAtPath: stage.path)
            }
        }
        try install(seconds: 1)
        let first = try #require(audio.entry(asset, onLoad: {}))
        try install(seconds: 0.5)
        let second = try #require(audio.entry(asset, onLoad: {}))
        #expect(first.info.duration == 1)
        #expect(second.info.duration == 0.5)
        #expect(second.peaks?.count == 100)
    }

    @Test func longSpeechLoadsOnceAndReprojectsAfterTrimming() async throws {
        var scene = Scene(id: "long", duration: 24)
        scene.audio = AudioRef(src: "voice.wav")
        var music = AudioRef(src: "bed.wav")
        music.duck = 18
        scene.sounds = [music]
        let project = try TempProject("long-speech")
        defer { project.remove() }
        let assets = project.store.assetsURL
        try tone(assets.appendingPathComponent("voice.wav"), seconds: 21) { $0 >= 19 && $0 < 20 ? 0.4 : 0 }
        let cache = AudioFileCache()
        var loads = 0
        scene.sounds?[0].mute = true
        #expect(cache.speech(in: scene, assets: assets, onLoad: { Issue.record("Unneeded analysis") }).isEmpty)
        scene.sounds?[0].mute = false
        for _ in 0..<5 {
            #expect(cache.speech(in: scene, assets: assets, onLoad: { loads += 1 }).isEmpty)
        }
        let deadline = ContinuousClock.now + .seconds(10)
        while loads == 0 && ContinuousClock.now < deadline { try await Task.sleep(for: .milliseconds(10)) }
        #expect(loads == 1)
        let phrases = cache.speech(in: scene, assets: assets, onLoad: {})
        #expect(phrases == SoundAudit.speechPhrases(scene, assets: assets))
        #expect(phrases.count == 1)
        let voice = try #require(phrases.first)
        #expect(voice.contains(19.5))
        scene.audio?.trim = 19.5
        scene.audio?.offset = 2
        let trimmed = cache.speech(in: scene, assets: assets, onLoad: {})
        #expect(trimmed == [2...(voice.upperBound - 17.5)])
        #expect(trimmed == SoundAudit.speechPhrases(scene, assets: assets))
        #expect(loads == 1)
        scene.audio?.mute = true
        #expect(cache.speech(in: scene, assets: assets, onLoad: {}).isEmpty)
    }

    @Test func duplicateAndMissingIDsUseSourceOrderWhileUniqueIDsRemainStable() throws {
        var scene = Scene(id: "duplicates", duration: 5)
        var named = AudioRef(src: "take.wav")
        named.id = "reused"
        var other = AudioRef(src: "lead.wav")
        other.id = "lead"
        scene.sounds = [named, other, AudioRef(src: "take.wav"), named]
        let (doc, project) = try makeDoc(scene: scene)
        defer { project.remove() }
        let keys = doc.soundStemLayout().rows.flatMap { $0.placements.map(\.key) }
        #expect(
            keys == [
                .legacy(index: 0, src: "take.wav"), .sound(id: "lead"), .legacy(index: 2, src: "take.wav"),
                .legacy(index: 3, src: "take.wav"),
            ])
    }
}
