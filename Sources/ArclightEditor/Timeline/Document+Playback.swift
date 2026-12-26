import ArclightCore
import QuartzCore

extension EditorDocument {

    /// A/B renders a half-open interval. Keep the picture on the same clock without
    /// changing the user's work area, even if the selection moves during playback.
    var comparisonPlaybackWindow: ClosedRange<Double>? {
        if let window = moment.reviewWindow { return window }
        let comparison = soundStudio.comparison
        guard comparison.active, comparison.hasBaseline else { return nil }
        return comparison.window
    }

    func cueComparisonIfOutside() {
        guard let window = comparisonPlaybackWindow else { return }
        let position = playing ? playTime : time
        guard position < window.lowerBound || position >= window.upperBound else { return }
        time = window.lowerBound
        playTime = time
        followPlayhead()
    }

    func tick() -> Double {
        guard playing else { return time }
        let now = CACurrentMediaTime()
        let comparison = comparisonPlaybackWindow
        if rate == 1 && (soundStudio.comparison.active ? soundStudio.comparison.preparing : preparingAudio) {
            lastTick = now
            return playTime
        }
        let step = PlaybackLoop.advance(
            playTime, by: (now - lastTick) * rate, duration: scene.duration, loop: loopEnabled,
            range: comparison ?? workArea)
        playTime = step.t
        lastTick = now
        if step.stop { playing = false; time = (playTime * fps).rounded() / fps; return playTime }
        if now - lastPublish > 1.0 / 30 {
            lastPublish = now
            ticking = true
            time = (playTime * fps).rounded(.down) / fps
            ticking = false
            followPlayhead()
        }
        return playTime
    }

    func togglePlay() {
        if let overview { overview.toggle(); return }
        if moment.reviewing && !momentReady && !playing { return }
        if playing {
            playing = false
            time = (playTime * fps).rounded() / fps
        } else {
            rate = 1
            cueComparisonIfOutside()
            playing = true
        }
    }

    func shuttle(_ dir: Double) {
        if moment.reviewing && !momentReady && dir != 0 { return }
        if dir == 0 { if playing { togglePlay() }; return }
        if playing && (rate > 0) == (dir > 0) {
            rate = max(-8, min(8, rate * 2))
        } else {
            rate = dir
            if dir == 1 { cueComparisonIfOutside() }
            if !playing { playing = true }
        }
        flash(String(format: "%@ %g×", rate < 0 ? "◀︎" : "▶︎", abs(rate)))
    }

    func clampedTime(_ t: Double) -> Double { min(max(0, t), maxTime) }

    func scrub(to t: Double, tolerance: Double) {
        if playing { playing = false }
        ticking = true
        time = clampedTime(snapTime(t, tolerance: tolerance))
        ticking = false
        redrawViewer()
        AudioPlayback.audition(self)
        scrubPublish?.cancel()
        if CACurrentMediaTime() - lastScrubPublish >= Self.scrubCatchUp {
            publishTime()
        } else {
            let w = DispatchWorkItem { [weak self] in self?.publishTime() }
            scrubPublish = w
            DispatchQueue.main.asyncAfter(deadline: .now() + Self.scrubCatchUp, execute: w)
        }
    }

    static let scrubCatchUp = 0.15

    func publishTime() {
        lastScrubPublish = CACurrentMediaTime()
        scrubPublish?.cancel()
        scrubPublish = nil
        withMutation(keyPath: \.time) {}
        stateChanged()
    }

    func step(_ frames: Int) {
        if playing { playing = false }
        time = max(0, min(maxTime, ((time * fps).rounded() + Double(frames)) / fps))
        AudioPlayback.audition(self)
        followPlayhead()
    }
}
