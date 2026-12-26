import AVFoundation
import ArclightCore
import QuartzCore

/// Coordinates matched-loudness A/B comparison playback for Sound Studio.
/// Prepares both rendered mixes off-main with generation checks and switches monitor-only
/// with a short fade at the exact same timeline position.
final class SoundStudioComparison {
    private weak var doc: EditorDocument?
    private static let queue = DispatchQueue(label: "arclight.sound.compare", qos: .userInitiated)
    private var generation = 0
    private var work: DispatchWorkItem?
    private var fileA: ProjectMix?
    private var fileB: ProjectMix?
    private var playerA: AVAudioPlayer?
    private var playerB: AVAudioPlayer?
    private var window: ClosedRange<Double> = 0...1
    private var matchResult: SoundCompareMix.MatchResult?

    private var selectionWatch: Watch<ClosedRange<Double>?>?

    init(doc: EditorDocument) {
        self.doc = doc
        // Observe only explicit selections. Watching viewTime would rerender on each playback tick.
        selectionWatch = Watch({ [weak doc] in
            guard let doc else { return nil }
            return doc.soundStudio.range?.closedRange ?? (doc.loopEnabled ? doc.workArea : nil)
        }) { [weak self, weak doc] in
            guard let doc, doc.soundStudio.comparison.active,
                doc.soundStudio.comparison.window != doc.effectiveCompareWindow()
            else { return }
            self?.prepare()
        }
    }

    deinit {
        work?.cancel()
        stopPlayers()
    }

    var isReady: Bool {
        playerA != nil && playerB != nil
    }

    /// A snapshot may end partway through (or before) the current selection.
    /// Pad after mastering so loops, fades and loudness retain their original scene boundary.
    static func renderSide(
        _ scene: Scene, assets: URL, range: ClosedRange<Double>
    ) -> (audio: Stereo, isWindowPreview: Bool, missing: [String]) {
        var result = SoundCompareMix.renderWindow(scene, assets: assets, range: range)
        let start = Int((range.lowerBound * Stereo.rate).rounded())
        let end = Int((range.upperBound * Stereo.rate).rounded())
        let padding = end - start - result.audio.count
        if padding > 0 {
            let silence = repeatElement(Float.zero, count: padding)
            result.audio.l.append(contentsOf: silence)
            result.audio.r.append(contentsOf: silence)
        }
        return (result.audio, result.isWindowPreview, result.missing)
    }

    func prepare() {
        guard let doc, let sceneA = doc.soundStudio.comparison.baselineScene else { return }
        let sceneB = doc.soundStudio.comparison.candidateScene ?? doc.scene
        let range = doc.effectiveCompareWindow()
        let assets = doc.assets
        // A saved manual comparison can resume while the review panel is closing.
        let reviewing = doc.moment.reviewing && doc.moment.savedComparison != nil

        generation += 1
        let token = generation
        work?.cancel()
        stopPlayers()
        doc.soundStudio.comparison.match = nil
        doc.soundStudio.comparison.preparing = true
        doc.soundStudio.comparison.error = nil
        doc.soundStudio.comparison.window = range
        if doc.playing && doc.rate == 1 { doc.cueComparisonIfOutside() }

        let job = DispatchWorkItem { [weak self] in
            let resA = Self.renderSide(sceneA, assets: assets, range: range)
            let resB = Self.renderSide(sceneB, assets: assets, range: range)
            let match = SoundCompareMix.matchGains(a: resA.audio, b: resB.audio)

            let built = Result<(ProjectMix, AVAudioPlayer, ProjectMix, AVAudioPlayer), Error> {
                if reviewing {
                    guard resA.missing.isEmpty, resB.missing.isEmpty else { throw MomentError.media }
                    guard resA.audio.l != resB.audio.l || resA.audio.r != resB.audio.r else {
                        throw MomentError.noChange
                    }
                }
                let mixA = try ProjectMix(resA.audio, includePeaks: false)
                let mixB = try ProjectMix(resB.audio, includePeaks: false)
                let pA = try AVAudioPlayer(contentsOf: mixA.url)
                let pB = try AVAudioPlayer(contentsOf: mixB.url)
                pA.isMeteringEnabled = true
                pB.isMeteringEnabled = true
                guard pA.prepareToPlay(), pB.prepareToPlay() else { throw MomentError.preview }
                return (mixA, pA, mixB, pB)
            }

            DispatchQueue.main.async { [weak self] in
                guard let self, token == self.generation, let doc = self.doc else { return }
                self.work = nil
                doc.soundStudio.comparison.preparing = false
                doc.soundStudio.comparison.isWindowPreview = resA.isWindowPreview || resB.isWindowPreview
                self.window = range
                self.matchResult = match
                switch built {
                case .success(let (mA, pA, mB, pB)):
                    doc.soundStudio.comparison.match = match
                    self.fileA = mA
                    self.fileB = mB
                    self.playerA = pA
                    self.playerB = pB
                    self.applyVolumes(fade: false)
                    if doc.soundStudio.comparison.active { doc.audioPlayback?.comparisonReady() }
                case .failure(let error):
                    if reviewing { doc.playing = false }
                    doc.soundStudio.comparison.error = error.localizedDescription
                }
            }
        }
        work = job
        Self.queue.asyncAfter(deadline: .now() + 0.08, execute: job)
    }

    func switchSide(_ side: SoundComparisonSide) {
        applyVolumes(fade: true)
    }

    static func localTime(_ time: Double, window: ClosedRange<Double>) -> Double? {
        guard time >= window.lowerBound, time < window.upperBound else { return nil }
        return time - window.lowerBound
    }

    func play(at sceneTime: Double, level: Float = 1) {
        guard let pA = playerA, let pB = playerB else { return }
        guard let local = Self.localTime(sceneTime, window: window) else { pause(); return }
        pA.currentTime = local
        pB.currentTime = local
        applyVolumes(fade: false, level: level)
        let startAt = pA.deviceCurrentTime + 0.01
        pA.play(atTime: startAt)
        pB.play(atTime: startAt)
    }

    func sync(to sceneTime: Double) {
        guard let pA = playerA, let pB = playerB else { return }
        guard let local = Self.localTime(sceneTime, window: window) else {
            if pA.isPlaying || pB.isPlaying { pause() }
            return
        }
        if (!pA.isPlaying && local < pA.duration) || (!pB.isPlaying && local < pB.duration) {
            play(at: sceneTime)
            return
        }
        if local < pA.duration && abs(pA.currentTime - local) > 0.06 { pA.currentTime = local }
        if local < pB.duration && abs(pB.currentTime - local) > 0.06 { pB.currentTime = local }
        applyVolumes(fade: false)
    }

    func pause() {
        playerA?.pause()
        playerB?.pause()
    }

    func stop() {
        generation += 1
        work?.cancel()
        work = nil
        stopPlayers()
    }

    func sampleMeter() -> (left: Double, right: Double, peakL: Double, peakR: Double)? {
        guard let doc else { return nil }
        let activePlayer = doc.soundStudio.comparison.side == .a ? playerA : playerB
        guard let p = activePlayer, p.isPlaying else { return nil }
        p.updateMeters()
        let l = Double(p.averagePower(forChannel: 0))
        let r = Double(p.averagePower(forChannel: p.numberOfChannels > 1 ? 1 : 0))
        let pl = Double(p.peakPower(forChannel: 0))
        let pr = Double(p.peakPower(forChannel: p.numberOfChannels > 1 ? 1 : 0))
        return (l, r, pl, pr)
    }

    private func stopPlayers() {
        playerA?.stop()
        playerB?.stop()
        playerA = nil
        playerB = nil
        fileA = nil
        fileB = nil
    }

    private func applyVolumes(fade: Bool, level: Float = 1) {
        guard let doc, let pA = playerA, let pB = playerB else { return }
        let base = doc.monitorVolume * level
        let useMatched = !doc.soundStudio.comparison.originalLevels && (matchResult?.status.isMatched == true)
        let gA = Float(useMatched ? (matchResult?.gainA ?? 1) : 1) * base
        let gB = Float(useMatched ? (matchResult?.gainB ?? 1) : 1) * base
        let targetA: Float = doc.soundStudio.comparison.side == .a ? gA : 0
        let targetB: Float = doc.soundStudio.comparison.side == .b ? gB : 0
        if fade {
            pA.setVolume(targetA, fadeDuration: 0.015)
            pB.setVolume(targetB, fadeDuration: 0.015)
        } else {
            pA.volume = targetA
            pB.volume = targetB
        }
    }
}
