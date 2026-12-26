import ArclightCore
import Foundation

extension AudioRef {
    var needsHigherIntensity: Bool { (minimumIntensity ?? .sparse) != .sparse }
}

/// The mixer and Tracks menu need counts, including missing and muted sources.
/// Resolving media, scheduling speech analysis and laying out waveforms belongs to the timeline.
struct StudioStemSummary {
    private var counts: [SoundStemRole: Int] = [:]
    private(set) var hasLayeredSounds = false

    init(_ scene: Scene) {
        if let ref = scene.audio { counts[SoundStemRole.resolve(ref.role, isReference: true)] = 1 }
        for clip in scene.sounds ?? [] {
            counts[SoundStemRole.resolve(clip.role, isReference: false), default: 0] += 1
            if clip.needsHigherIntensity { hasLayeredSounds = true }
        }
    }

    var occupied: Set<SoundStemRole> { Set(counts.keys) }
    subscript(role: SoundStemRole) -> Int { counts[role] ?? 0 }
}

extension EditorDocument {
    var canOpenSoundStudio: Bool {
        !isThumbnail && !isEmptyWorkspace && !cinema && !viewerOnly && overview == nil
    }

    var soundTrackCount: Int { (scene.sounds?.count ?? 0) + (scene.audio == nil ? 0 : 1) }

    var soundGroups: Set<SoundStemRole> { StudioStemSummary(scene).occupied }

    var mixRoles: [SoundStemRole] { mixRoles(in: StudioStemSummary(scene)) }

    /// A mute, gain adjustment or monitor solo still applies to the next clip added to an empty group.
    func mixRoles(in summary: StudioStemSummary) -> [SoundStemRole] {
        SoundStemRole.ordered.filter {
            soundStudio.showEmptyStems || summary[$0] > 0 || !stemMix($0).isNeutral || soundStudio.soloStem == $0
        }
    }

    private func prepareSoundTracks() {
        let selected = resolvedClip(for: selectedSound)
        soundStudio.prepareTracks(
            count: soundTrackCount, groups: soundGroups, selection: selected?.key, role: selected?.role)
    }

    /// Explicitly opening a fitted audio overview can still restore the previous
    /// Motion view. The workspace switch shares a single live viewport both ways.
    enum SoundFraming { case keep, fitScene }

    func setSoundStudioActive(_ on: Bool, framing: SoundFraming = .fitScene) {
        if on != soundStudio.active { hideMoment() }
        if on {
            guard !isThumbnail, !isEmptyWorkspace else { return }
            if cinema { cinema = false }
            if viewerOnly { viewerOnly = false }
            guard !soundStudio.active else { return }
            soundStudio.savedMotionView = framing == .fitScene ? (tlOffset, tlVisible) : nil
            soundStudio.inspectorTab = selectedSound == nil ? .mix : .clip
            prepareSoundTracks()
            soundStudio.active = true
            if framing == .fitScene { zoomToFit(animated: false) }
        } else {
            guard soundStudio.active else { return }
            closePerformance()
            endSoundComparison()
            clearAnySolo()
            soundStudio.active = false
            if let saved = soundStudio.savedMotionView {
                zoomTween?.invalidate(); zoomTween = nil
                tlVisible = saved.span
                setTimelineOffset(saved.offset)
                soundStudio.savedMotionView = nil
            }
        }
    }

    func resetSoundStudioForTarget() {
        soundStudio.resetTransient()
        if isThumbnail || isEmptyWorkspace {
            soundStudio.active = false
        } else if soundStudio.active {
            prepareSoundTracks()
        }
    }

    func reconcileSoundStudio() {
        reconcilePerformance()
        reconcileSoundRange()
        if let baseline = soundStudio.comparison.baselineScene, baseline.id != scene.id {
            endSoundComparison()
        }
    }

    // MARK: - Persistent Stem Mix & Transient Solo

    func stemMix(_ role: SoundStemRole) -> SoundStemMix {
        scene.stemMix(for: role) ?? SoundStemMix()
    }

    func setStemGain(_ role: SoundStemRole, gain: Double?) {
        if let gain {
            guard gain.isFinite, (0...4).contains(gain) else { return }
        }
        let cleaned = gain.map { min(4, max(0, ($0 * 1000).rounded() / 1000)) }
        edit(grow: false) { scene in
            scene.editStemMix(role) { $0.gain = SoundStemMix.normalizedGain(cleaned) }
        }
    }

    func toggleStemMute(_ role: SoundStemRole) {
        edit(grow: false) { scene in
            scene.editStemMix(role) { $0.mute = $0.isMuted ? nil : true }
        }
    }

    func toggleStemSolo(_ role: SoundStemRole) {
        if soundStudio.soloStem == role {
            soundStudio.soloStem = nil
        } else {
            leaveComparisonForSolo()
            soloSound = nil
            soundStudio.soloStem = role
            soundStudio.focusedStem = role
        }
    }

    func toggleClipSolo(_ id: String) {
        if soloSound == id {
            soloSound = nil
        } else {
            leaveComparisonForSolo()
            soundStudio.soloStem = nil
            selection = nil
            multiSelection = []
            selectedSound = id
            soloSound = id
        }
    }

    /// Solo monitors the current scene. Preserve A and let either comparison button resume it.
    private func leaveComparisonForSolo() {
        if moment.reviewing { hideMoment() }
        guard soundStudio.comparison.active else { return }
        soundStudio.comparisonController?.stop()
        soundStudio.comparison.active = false
        soundStudio.comparison.preparing = false
        soundStudio.comparison.match = nil
        soundStudio.comparison.error = nil
    }

    func clearAnySolo() {
        soundStudio.soloStem = nil
        soloSound = nil
    }

    func setSoundIntensity(_ level: SoundIntensity) {
        edit(grow: false) { s in
            s.soundIntensity = level == .full ? nil : level
        }
    }

    // MARK: - Matched-Loudness A/B Comparison

    func effectiveCompareWindow() -> ClosedRange<Double> {
        if moment.savedComparison != nil, let window = moment.reviewWindow { return window }
        let dur = max(0.05, scene.duration)
        for span in [soundStudio.range?.closedRange, loopEnabled ? workArea : nil].compactMap({ $0 }) {
            let lo = max(0, min(dur, span.lowerBound))
            let hi = min(dur, span.upperBound)
            if hi > lo { return lo...(dur > 180 ? min(hi, lo + 30) : hi) }
        }
        if dur <= 180 {
            return 0...dur
        }
        let lo = max(0, min(dur - 30, viewTime - 5))
        return lo...min(dur, lo + 30)
    }

    func captureSoundBaseline(label: String = "Snapshot A") {
        if moment.reviewing { hideMoment() }
        clearAnySolo()
        soundStudio.comparison.baselineScene = scene
        soundStudio.comparison.baselineLabel = label
        soundStudio.comparison.candidateScene = nil
        soundStudio.comparison.candidateLabel = nil
        soundStudio.comparison.window = effectiveCompareWindow()
        soundStudio.comparison.active = true
        soundStudio.comparison.side = .b
        soundStudio.comparison.error = nil
        prepareSoundComparison()
        flash("Captured A (\(label)) · switch A / B to compare at matched loudness")
    }

    func setSoundCompareSide(_ side: SoundComparisonSide) {
        guard soundStudio.comparison.hasBaseline else { return }
        let resuming = !soundStudio.comparison.active
        clearAnySolo()
        soundStudio.comparison.side = side
        soundStudio.comparison.active = true
        if resuming { prepareSoundComparison() } else { soundStudio.comparisonController?.switchSide(side) }
    }

    func toggleSoundCompareSide() {
        guard soundStudio.comparison.hasBaseline else { return }
        setSoundCompareSide(soundStudio.comparison.side == .a ? .b : .a)
    }

    func endSoundComparison() {
        if moment.reviewing { hideMoment(); return }
        soundStudio.comparisonController?.stop()
        soundStudio.comparison.reset()
    }

    func prepareSoundComparison() {
        guard soundStudio.comparison.hasBaseline else { return }
        if soundStudio.comparisonController == nil {
            soundStudio.comparisonController = SoundStudioComparison(doc: self)
        }
        soundStudio.comparisonController?.prepare()
    }
}
