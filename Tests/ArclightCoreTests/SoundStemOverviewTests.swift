import Foundation
import Testing

@testable import ArclightCore
@testable import ArclightEditor

struct SoundStemOverviewTests {
    private func placement(
        _ id: String, peaks: [Float]? = [1], excluded: Bool = false, stemMuted: Bool = false,
        missing: Bool = false, edit: (inout AudioRef) -> Void = { _ in }
    ) -> SoundClipPlacement {
        var ref = AudioRef(src: "file.wav")
        ref.id = id
        edit(&ref)
        return SoundClipPlacement(
            key: .sound(id: id), ref: ref, clip: AudioClip(ref, fileDuration: 2, sceneDuration: 6),
            peaks: peaks, role: .music, isReference: false, isRoleInferred: false, isMissingMedia: missing,
            isMutedByClip: ref.mute == true, isMutedByStem: stemMuted, isIntensityExcluded: excluded, slot: 0)
    }

    private func overview(_ items: [SoundClipPlacement], gain: Double = 1) -> SoundStemOverview {
        SoundStemOverview(placements: items, gain: gain, offset: 0, pixelsPerSecond: 2, width: 14)
    }

    @Test func allLayersContributeWithoutSummingOrFillingGaps() {
        let clips = [
            placement("first", peaks: [0]),
            placement("second") {
                $0.offset = 1; $0.gain = 0.5
            },
            placement("third") {
                $0.offset = 1; $0.gain = 0.25
            },
            placement("muted") { $0.mute = true },
            placement("excluded", excluded: true),
            placement("stem", stemMuted: true),
            placement("missing", missing: true) { $0.offset = 4 },
        ]
        let bins = overview(clips, gain: 0.5).columns()
        #expect(bins == overview(clips.reversed(), gain: 0.5).columns())
        #expect(bins[0].active == 1 && bins[0].peak == 0)
        #expect(bins[2].active == 3 && bins[2].peak == 0.25 && bins[2].onset)
        #expect(!bins[6].occupied)
        #expect(bins[9].occupied && bins[9].active == 0 && bins[9].peak == 0)
        #expect(overview(clips, gain: 0).columns().allSatisfy { $0.active == 0 && $0.peak == 0 })
    }

    @Test func processedRateTrimLoopAndSceneEdgesUseOneClock() {
        let p = placement("loop", peaks: [1, 1, 0.25, 0.5]) {
            $0.rate = 2
            $0.trim = 1
            $0.loop = true
            $0.loopFade = 0
            $0.offset = -0.5
            $0.fadeIn = 1
            $0.length = 10
        }
        let bins = overview([p]).columns()
        #expect(bins[0].peak == 0.125)
        #expect(bins[1].peak == 0.1875)
        #expect(bins[2].peak == 0.5)
        #expect(bins[11].peak == 0.25)
        #expect(!bins[12].occupied)
    }

    @Test func cacheReplacesPendingPeaksAndTracksViewport() {
        let cache = SoundStemOverview.Cache()
        let pending = overview([placement("a", peaks: nil)])
        let loaded = overview([placement("a")])
        let first = cache.columns(for: .music, input: pending)
        #expect(first[0].active == 1 && first[0].peak == 0)
        #expect(cache.columns(for: .music, input: loaded)[0].peak == 1)
        let scrolled = SoundStemOverview(
            placements: loaded.placements, gain: 1, offset: 1.75, pixelsPerSecond: 2, width: 3)
        #expect(cache.columns(for: .music, input: scrolled).map(\.occupied) == [true, false, false])
    }

    @MainActor @Test func allLanesStayVisibleWhileMovingAndFolding() throws {
        var scene = Scene(id: "layers", duration: 8)
        scene.sounds = (0..<5).map { i in
            var ref = AudioRef(src: "tap.wav")
            ref.id = "tap-\(i)"
            ref.offset = Double(i)
            return ref
        }
        let box = try TempProject(scenes: [scene])
        defer { box.remove() }
        let silence = [Float](repeating: 0, count: Int(Stereo.rate))
        try SceneMix.write(Stereo(l: silence, r: silence), to: box.store.assetsURL.appendingPathComponent("tap.wav"))
        let doc = try EditorDocument(url: box.url)
        func row() throws -> SoundStemRow { try #require(doc.soundStemLayout().row(for: .sfx)) }
        doc.setSoundStudioActive(true)
        #expect(try row().visiblePlacements.count == 5)
        for i in 1..<5 { doc.editSoundClip(.sound(id: "tap-\(i)"), grow: false) { $0.offset = 0 } }
        let stack = try row()
        #expect(stack.expanded && stack.visiblePlacements.count == 5)
        #expect(stack.height == TL.stemRowH + 5 * TL.stemLaneH)
        for p in stack.visiblePlacements {
            let rect = SoundClipGeometry.box(for: p, in: stack, map: TimeMap(doc: doc, width: 420))
            #expect(stack.lane(atY: rect.midY)?.key == p.key)
        }
        let key = SoundClipKey.sound(id: "tap-4")
        #expect(stack.selection(key)?.displayName == "tap-4")
        doc.soundStudio.expandedStems.remove(.sfx)
        #expect(try row().visiblePlacements.isEmpty)
        #expect(try row().height == TL.stemRowH)
        doc.inspectStudioClip(try #require(stack.selection(key)))
        #expect(doc.soundStudio.revealClip == key)
        for i in 1..<5 { doc.editSoundClip(.sound(id: "tap-\(i)"), grow: false) { $0.offset = Double(i) } }
        let flat = try row()
        #expect(!flat.showsOverview && flat.visiblePlacements.count == 5)
        #expect(flat.visiblePlacements.map(\.slot) == Array(0..<5))
    }
}
