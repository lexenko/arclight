import Testing

@testable import ArclightCore
@testable import ArclightEditor

@MainActor @Suite(.serialized)
struct StudioStemSummaryTests {
    @Test func roleCountsIncludeMutedMissingAndLegacyClipsAndMatchTheTimeline() throws {
        let fixture = try TempProject(scenes: [Scene(id: "sample", duration: 5)])
        defer { fixture.remove() }
        let doc = try EditorDocument(url: fixture.url)
        doc.setSoundStudioActive(true)
        let roles: [String?] = [nil, "ambience", "voice", "future", "music", "sfx"]
        for (n, role) in roles.enumerated() {
            var reference = AudioRef(src: "absent.wav")
            reference.role = role
            doc.scene.audio = reference
            doc.scene.sounds = roles.enumerated().map { index, tag in
                var clip = AudioRef(src: "absent.wav")
                clip.role = tag
                clip.id = index % 2 == 0 ? nil : "duplicate"
                clip.minimumIntensity = index == 2 ? .full : .sparse
                clip.mute = true
                return clip
            }
            doc.scene.soundIntensity = .sparse
            let before = doc.scene
            var expected: [SoundStemRole: Int] = [.sfx: 3, .voice: 1, .music: 1, .ambience: 1]
            expected[SoundStemRole.resolve(role, isReference: true), default: 0] += 1
            let summary = StudioStemSummary(doc.scene)
            #expect(summary.hasLayeredSounds)
            #expect(doc.soundGroups == Set(expected.keys))
            #expect(doc.soundStudio.trackRoles(occupied: summary.occupied) == doc.soundStemLayout().rows.map(\.role))
            #expect(doc.mixRoles == SoundStemRole.ordered)
            for row in doc.soundStemLayout().rows {
                #expect(summary[row.role] == expected[row.role])
                #expect(row.placements.count == expected[row.role])
            }
            #expect(doc.soundStemLayout(includeReference: false).rows.flatMap(\.placements).count == roles.count)
            #expect(doc.soundTrackCount == roles.count + 1)
            #expect(doc.scene == before, "Iteration \(n) changed the authored scene")
        }
    }

    @Test func onlyNonReferenceClipsAboveSparseExposeIntensityControls() {
        var scene = Scene(id: "level", duration: 3)
        var clip = AudioRef(src: "sound.wav")
        clip.minimumIntensity = .full
        scene.audio = clip
        #expect(!StudioStemSummary(scene).hasLayeredSounds)
        for level in SoundIntensity.allCases {
            clip.minimumIntensity = level
            scene.sounds = [clip]
            #expect(StudioStemSummary(scene).hasLayeredSounds == (level != .sparse))
        }
    }

    @Test func emptyConfiguredAndSoloedGroupsBelongToTheMixWithoutCreatingTracks() throws {
        let fixture = try TempProject(scenes: [Scene(id: "empty", duration: 2)])
        defer { fixture.remove() }
        let doc = try EditorDocument(url: fixture.url)
        doc.scene.stemMix = [
            "music": SoundStemMix(gain: 1), "voice": SoundStemMix(mute: true), "sfx": SoundStemMix(gain: 0.7),
        ]
        doc.setSoundStudioActive(true)
        doc.soundStudio.soloStem = .ambience
        #expect(doc.mixRoles == [.ambience, .sfx, .voice])
        #expect(doc.soundGroups.isEmpty)
        #expect(doc.soundStemLayout().rows.isEmpty)
        doc.soundStudio.showEmptyStems = true
        #expect(doc.mixRoles == SoundStemRole.ordered)
        #expect(doc.soundStemLayout().rows.map(\.role) == SoundStemRole.ordered)
        doc.soundStudio.showEmptyStems = false
        doc.setSoundStudioActive(false)
        #expect(doc.soundStemLayout().rows.map(\.role) == SoundStemRole.ordered)
    }
}
