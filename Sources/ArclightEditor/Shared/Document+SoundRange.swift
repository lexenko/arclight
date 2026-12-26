import Foundation

extension EditorDocument {
    var soundFrameGrid: SoundFrameGrid { SoundFrameGrid(duration: scene.duration, fps: fps) }

    func reconcileSoundRange() {
        guard let range = soundStudio.range else { return }
        let updated = soundFrameGrid.range(range.startFrame, range.endFrameExclusive)
        if updated != range { soundStudio.range = updated }
    }

    func setSoundRange(from a: Double, to b: Double) {
        let grid = soundFrameGrid
        setSoundRange(frames: grid.frame(at: min(a, b)), endExclusive: grid.frame(at: max(a, b)))
    }

    func setSoundRange(frames start: Int, endExclusive: Int) {
        guard moment.pinnedPassage == nil else { return }
        soundStudio.range = soundFrameGrid.range(start, endExclusive)
    }

    func markSoundRangeBoundary(isStart: Bool) {
        guard moment.pinnedPassage == nil else { return }
        let range = soundFrameGrid.marking(start: isStart, at: viewTime, current: soundStudio.range)
        soundStudio.range = range
        flash(isStart ? "Range start f\(range.startFrame)" : "Range end f\(range.endFrameExclusive)")
    }

    func clearSoundRange() {
        guard moment.pinnedPassage == nil else { return }
        soundStudio.range = nil
    }

    func loopSoundRange() {
        guard moment.pinnedPassage == nil else { return }
        guard let r = soundStudio.range else { return }
        workArea = r.closedRange
        loopEnabled = true
        playing = false
        time = clampedTime(r.startSeconds)
        followPlayhead()
        flash("Looping \(TransportBar.timecode(r.startSeconds))–\(TransportBar.timecode(r.endSeconds))")
    }
}
