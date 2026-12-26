import Foundation
import QuartzCore
import Testing

@testable import ArclightCore
@testable import ArclightEditor

@MainActor @Suite(.serialized) struct SoundWorkspaceTests {
    @Test func dockedChatKeepsPictureAndMixWhileBrowserCanCollapse() {
        for width in [680.0, 736, 1020, 1200, 1440] {
            let fit = SoundWorkspaceLayout(
                size: CGSize(width: width, height: 632), browser: 258, inspector: 328, timeline: 500)
            let handles = fit.browser == 0 ? 1.0 : 2.0
            #expect(fit.inspector >= 300)
            #expect(fit.picture >= 360)
            #expect(fit.browser == 0 ? width < 1020 : fit.browser >= 212)
            #expect(fit.browser + fit.picture + fit.inspector + handles * PanelWidths.handle == width)
            #expect(fit.timeline <= 632 - 274)
        }
        let hidden = SoundWorkspaceLayout(
            size: CGSize(width: 1200, height: 800), browser: 0, inspector: 0, timeline: 298)
        #expect(hidden.picture == 1200 && hidden.timeline == 298)
    }

    @Test func studioPreservesMotionZoomAndClipInspectionNeverSeeks() throws {
        var s = Scene(id: "shot", duration: 12)
        var ref = AudioRef(src: "tone.wav")
        ref.id = "Bell"
        ref.role = "sfx"
        ref.offset = 3
        ref.length = 1
        s.sounds = [ref]
        let box = try TempProject(scenes: [s])
        defer { box.remove() }
        try tone(box.store.assetsURL.appendingPathComponent(ref.src), seconds: 1)
        let doc = try EditorDocument(url: box.url)
        let loadedScene = doc.scene
        doc.tlVisible = 5
        doc.tlOffset = 1.25
        doc.time = 2
        doc.setSoundStudioActive(true)
        #expect(doc.tlOffset == 0 && doc.tlVisible > 12 && doc.tlVisible < 13)
        doc.setSoundStudioActive(true)
        let p = try #require(doc.soundStemLayout().placement(for: .sound(id: "Bell")))
        #expect(!p.containsPlayhead(2.999) && p.containsPlayhead(3) && !p.containsPlayhead(4))
        #expect(p.matchesSearch("  bELL  tone.wa FOLEY ") && !p.matchesSearch("Bell score"))
        doc.inspectStudioClip(p)
        #expect(doc.time == 2 && doc.selectedSound == "Bell" && doc.soundStudio.inspectorTab == .clip)
        #expect(doc.soundStudio.focusedStem == .sfx)
        doc.selectSoundClip(nil)
        #expect(doc.soundStudio.inspectorTab == .mix)
        doc.cueStudioClip(p)
        #expect(doc.time == 3)
        doc.setSoundStudioActive(false)
        #expect(doc.tlVisible == 5)
        #expect(doc.tlOffset == 1.25)
        #expect(doc.scene == loadedScene)
    }

    @Test func soloSuspendsComparisonAndResumingEitherSideClearsSolo() throws {
        var s = Scene(id: "shot", duration: 3)
        var ref = AudioRef(src: "tone.wav")
        ref.id = "step"
        ref.role = "sfx"
        s.sounds = [ref]
        let box = try TempProject(scenes: [s])
        defer { box.remove() }
        try tone(box.store.assetsURL.appendingPathComponent(ref.src), seconds: 1)
        let doc = try EditorDocument(url: box.url)
        doc.setSoundStudioActive(true)
        doc.captureSoundBaseline()
        let comparison = doc.soundStudio.comparison
        let before = doc.scene
        doc.toggleStemSolo(.sfx)
        #expect(!comparison.active && !comparison.preparing && comparison.baselineScene == before)
        #expect(doc.soundStudio.soloStem == .sfx)
        doc.setSoundCompareSide(.a)
        #expect(comparison.active && comparison.side == .a && doc.soundStudio.soloStem == nil)
        doc.toggleClipSolo("step")
        #expect(doc.soloSound == "step" && !comparison.active && comparison.baselineScene == before)
        doc.setSoundCompareSide(.b)
        #expect(comparison.active && comparison.side == .b && doc.soloSound == nil)
        doc.setSoundStudioActive(false)
        #expect(!comparison.hasBaseline && !comparison.active && doc.scene == before)
    }

    @Test func comparisonCuesOnlyOutsideTheRenderedWindowAndLeavesWorkAreaIntact() throws {
        let box = try TempProject(scenes: [Scene(id: "shot", duration: 12)])
        defer { box.remove() }
        let doc = try EditorDocument(url: box.url)
        doc.setSoundStudioActive(true)
        doc.workArea = 0...2
        doc.loopEnabled = false
        doc.setSoundRange(from: 6, to: 8)
        doc.time = 0
        doc.captureSoundBaseline()
        defer { doc.playing = false; doc.endSoundComparison() }
        #expect(doc.time == 0)
        doc.togglePlay()
        #expect(doc.playTime == 6 && doc.time == 6)
        doc.lastTick = CACurrentMediaTime() - 4
        #expect(doc.tick() == 6 && doc.playing)
        doc.soundStudio.comparison.preparing = false
        doc.lastTick = CACurrentMediaTime() - 2.5
        #expect(doc.tick() == 8 && !doc.playing)
        doc.togglePlay()
        #expect(doc.playTime == 6)
        doc.togglePlay()
        doc.time = 7
        doc.loopEnabled = true
        doc.togglePlay()
        #expect(doc.playTime == 7)
        doc.lastTick = CACurrentMediaTime() - 1.1
        let wrapped = doc.tick()
        #expect(doc.playing && wrapped >= 6 && wrapped < 8)
        doc.setSoundRange(from: 9, to: 11)
        doc.prepareSoundComparison()
        #expect(doc.playTime == 9 && doc.comparisonPlaybackWindow == 9...11)
        doc.togglePlay()
        doc.endSoundComparison()
        #expect(doc.workArea == 0...2 && doc.loopEnabled && doc.comparisonPlaybackWindow == nil)
        doc.time = 0.5
        doc.togglePlay()
        #expect(doc.playTime == 0.5)
    }
}
