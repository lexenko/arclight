import Testing

@testable import ArclightCore
@testable import ArclightEditor

@MainActor @Suite(.serialized)
struct SoundRangeTests {
    @Test func partialFinalFrameIncludesTheWholeClip() {
        let grid = SoundFrameGrid(duration: 1.01, fps: 30)
        var ref = AudioRef(src: "take.wav")
        ref.offset = 0.241
        let clip = AudioClip(ref, fileDuration: 2, sceneDuration: 1.01)
        let selection = SoundTimelineRange.enclosing(clip, fps: grid.fps, duration: 1.01)
        #expect(selection.startFrame == 7 && selection.endFrameExclusive == 30)
        #expect(selection.containsClip(clip, duration: 1.01))
        #expect(!grid.range(7, 29).containsClip(clip, duration: 1.01))
        #expect(!grid.range(8, 30).containsClip(clip, duration: 1.01))
    }

    @Test func reversingMarksKeepsOneSecondOrTheRemainingFrames() {
        let grid = SoundFrameGrid(duration: 10, fps: 29.97)
        let original = grid.range(30, 60)
        #expect(grid.marking(start: true, at: 4, current: original) == grid.range(120, 150))
        #expect(grid.marking(start: false, at: 0.5, current: original) == grid.range(0, 15))
        #expect(grid.marking(start: true, at: 10, current: nil) == grid.range(299, 300))
        #expect(grid.marking(start: false, at: 0, current: nil) == grid.range(0, 1))
    }

    @Test func reframeAndUndoPreserveAValidSelection() throws {
        let (doc, temp) = try makeDoc(scene: Scene(id: "range", duration: 10))
        defer { temp.remove() }
        doc.setSoundStudioActive(true)
        doc.setSoundRange(from: 7, to: 5)
        #expect(doc.soundStudio.range == SoundTimelineRange(startFrame: 150, endFrameExclusive: 210, fps: 30))
        doc.edit(grow: false) {
            $0.duration = 2; $0.fps = 24
        }
        #expect(doc.soundStudio.range == SoundTimelineRange(startFrame: 47, endFrameExclusive: 48, fps: 24))
        doc.undo()
        #expect(doc.soundStudio.range == SoundTimelineRange(startFrame: 47, endFrameExclusive: 48, fps: 30))
        doc.project.fps = 60
        #expect(doc.soundStudio.range == SoundTimelineRange(startFrame: 47, endFrameExclusive: 48, fps: 60))
        doc.redo()
        #expect(doc.soundStudio.range == SoundTimelineRange(startFrame: 47, endFrameExclusive: 48, fps: 24))
        doc.project.fps = 25
        #expect(doc.soundStudio.range?.fps == 24)
    }

    @Test func draftUsesTheExactDisplayedRangeAndOnlyExpandsWholeSceneActions() throws {
        var scene = Scene(id: "precision", duration: 9.02)
        scene.fps = 23.976
        let (doc, temp) = try makeDoc(scene: scene)
        defer { temp.remove() }
        doc.setSoundRange(frames: 27, endExclusive: 59)
        let explicit = try #require(doc.soundStudio.range)
        let target = doc.makeSoundTimelineTarget(wholeScene: true)
        for action in SoundTimelineAction.allCases {
            let draft = SoundTimelinePrompt.compose(action: action, target: target)
            let whole = action == .matchPicture || action == .rebalanceMix
            let range = whole ? doc.soundFrameGrid.whole : explicit
            #expect(draft.range == range)
            #expect(draft.reference.contains("range startFrame=\(range.startFrame) "))
            #expect(draft.reference.contains(" endFrameExclusive=\(range.endFrameExclusive) "))
            #expect(draft.reference.contains("wholeScene=true") == whole)
        }
    }

    @Test func degenerateBoundsStayWithinOneFrame() {
        let grid = SoundFrameGrid(duration: 0.001, fps: .nan)
        #expect(grid.frameCount == 1 && grid.fps == 30)
        #expect(grid.range(.max, .min) == grid.whole)
        #expect(grid.enclosing(.infinity, -.infinity) == grid.whole)
        #expect(SoundTimelineRange(startFrame: .max, endFrameExclusive: .max, fps: 0).endFrameExclusive == Int.max)
    }
}
