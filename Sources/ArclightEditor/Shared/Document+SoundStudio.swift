import ArclightCore
import Foundation

extension EditorDocument {
    var canOpenSoundStudio: Bool {
        !isThumbnail && !isEmptyWorkspace && !cinema && !viewerOnly && overview == nil
    }

    var soundTrackCount: Int { (scene.sounds?.count ?? 0) + (scene.audio == nil ? 0 : 1) }

    var soundGroups: Set<SoundStemRole> {
        var roles = Set((scene.sounds ?? []).map { SoundStemRole.resolve($0.role, isReference: false) })
        if let ref = scene.audio { roles.insert(SoundStemRole.resolve(ref.role, isReference: true)) }
        return roles
    }

    private func prepareSoundTracks() {
        let selected = soundClipKey(forSelection: selectedSound)
        let role = selected.flatMap { key in
            soundRef(key).map { SoundStemRole.resolve($0.role, isReference: key == .reference) }
        }
        soundStudio.prepareTracks(count: soundTrackCount, groups: soundGroups, selection: selected, role: role)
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
        soundStudio.rangeFPS = fps
        if isThumbnail || isEmptyWorkspace {
            soundStudio.active = false
        } else if soundStudio.active {
            prepareSoundTracks()
        }
    }

    func reconcileSoundStudio() {
        reconcilePerformance()
        soundStudio.rangeFPS = fps
        let maxFrame = max(1, Int((scene.duration * fps).rounded()))
        if let lo = soundStudio.rangeStartFrame, let hi = soundStudio.rangeEndFrameExclusive {
            let clampedLo = min(max(0, lo), maxFrame - 1)
            let clampedHi = min(max(clampedLo + 1, hi), maxFrame)
            if clampedHi <= clampedLo {
                clearSoundRange()
            } else if clampedLo != lo || clampedHi != hi {
                soundStudio.rangeStartFrame = clampedLo
                soundStudio.rangeEndFrameExclusive = clampedHi
            }
        }
        if let baseline = soundStudio.comparison.baselineScene, baseline.id != scene.id {
            endSoundComparison()
        }
    }

    // MARK: - Stable Clip Identification & Safe ID-Based Edits

    func soundClipKey(forSelection id: String?) -> SoundClipKey? {
        guard let id else { return nil }
        if id == Self.sceneAudioId { return scene.audio != nil ? .reference : nil }
        if scene.sound(id) != nil { return .sound(id: id) }
        return nil
    }

    func soundRef(_ key: SoundClipKey) -> AudioRef? {
        switch key {
        case .reference: return scene.audio
        case .sound(let id): return scene.sound(id)
        case .legacy(let index, let src):
            guard let list = scene.sounds, list.indices.contains(index), list[index].src == src else { return nil }
            return list[index]
        }
    }

    func selectSoundClip(_ key: SoundClipKey?) {
        guard let key else {
            selectedSound = nil
            return
        }
        selection = nil
        multiSelection = []
        switch key {
        case .reference:
            if scene.audio != nil { selectedSound = Self.sceneAudioId }
        case .sound(let id):
            if scene.sound(id) != nil { selectedSound = id }
        case .legacy(let index, let src):
            // Promote a legacy clip without a unique ID on selection/edit only when edited;
            // if it happens to have an ID now, select it.
            if let list = scene.sounds, list.indices.contains(index), list[index].src == src,
                let id = list[index].id, !id.isEmpty
            {
                selectedSound = id
            }
        }
    }

    /// Safe ID-based clip edit helper. Promotes legacy nil/duplicate IDs to a unique `SceneOps` ID
    /// within the same undoable transaction.
    @discardableResult
    func editSoundClip(
        _ key: SoundClipKey,
        grow: Bool = false,
        _ mutate: (inout AudioRef) -> Void
    ) -> SoundClipKey? {
        var resultingKey: SoundClipKey?
        switch key {
        case .reference:
            guard scene.audio != nil else { return nil }
            edit(grow: grow) { s in
                guard var a = s.audio else { return }
                mutate(&a)
                s.audio = a
            }
            resultingKey = .reference
        case .sound(let id):
            guard scene.sounds?.contains(where: { $0.id == id }) == true else { return nil }
            edit(grow: grow) { s in
                guard var list = s.sounds, let idx = list.firstIndex(where: { $0.id == id }) else { return }
                mutate(&list[idx])
                s.sounds = list
            }
            resultingKey = .sound(id: id)
        case .legacy(let index, let src):
            guard let current = scene.sounds, current.indices.contains(index), current[index].src == src else {
                return nil
            }
            let assignedId = SceneOps.uniqueSoundId(src, in: current)
            edit(grow: grow) { s in
                guard var list = s.sounds, list.indices.contains(index), list[index].src == src else { return }
                list[index].id = assignedId
                mutate(&list[index])
                s.sounds = list
            }
            let newKey = SoundClipKey.sound(id: assignedId)
            selectedSound = assignedId
            resultingKey = newKey
        }
        return resultingKey
    }

    func assignSoundRole(_ key: SoundClipKey, role: SoundStemRole) {
        let updated = editSoundClip(key, grow: false) { ref in
            ref.role = role.rawValue
        }
        if let updated {
            soundStudio.expandedStems.insert(role)
            soundStudio.revealClip = updated
            soundStudio.focusedStem = role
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
        edit(grow: false) { s in
            var map = s.stemMix ?? [:]
            var entry = map[role.rawValue] ?? SoundStemMix()
            entry.gain = SoundStemMix.normalizedGain(cleaned)
            if entry.isNeutral {
                map.removeValue(forKey: role.rawValue)
            } else {
                map[role.rawValue] = entry
            }
            s.stemMix = map.isEmpty ? nil : map
        }
    }

    func toggleStemMute(_ role: SoundStemRole) {
        edit(grow: false) { s in
            var map = s.stemMix ?? [:]
            var entry = map[role.rawValue] ?? SoundStemMix()
            entry.mute = entry.isMuted ? nil : true
            if entry.isNeutral {
                map.removeValue(forKey: role.rawValue)
            } else {
                map[role.rawValue] = entry
            }
            s.stemMix = map.isEmpty ? nil : map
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

    // MARK: - AI Timeline Range (independent of playback loop workArea)

    func setSoundRange(from a: Double, to b: Double) {
        guard moment.pinnedPassage == nil else { return }
        let safeFPS = fps > 0 && fps.isFinite ? fps : 30
        let loSec = max(0, min(scene.duration, min(a, b)))
        let hiSec = max(0, min(scene.duration, max(a, b)))
        let startF = Int((loSec * safeFPS).rounded())
        let endF = max(startF + 1, Int((hiSec * safeFPS).rounded()))
        let maxF = max(1, Int((scene.duration * safeFPS).rounded()))
        soundStudio.rangeFPS = safeFPS
        soundStudio.rangeStartFrame = min(startF, maxF - 1)
        soundStudio.rangeEndFrameExclusive = min(endF, maxF)
    }

    func setSoundRange(frames start: Int, endExclusive: Int) {
        guard moment.pinnedPassage == nil else { return }
        let safeFPS = fps > 0 && fps.isFinite ? fps : 30
        let maxF = max(1, Int((scene.duration * safeFPS).rounded()))
        let lo = min(max(0, start), maxF - 1)
        let hi = min(max(lo + 1, endExclusive), maxF)
        soundStudio.rangeFPS = safeFPS
        soundStudio.rangeStartFrame = lo
        soundStudio.rangeEndFrameExclusive = hi
    }

    func markSoundRangeBoundary(isStart: Bool) {
        guard moment.pinnedPassage == nil else { return }
        let safeFPS = fps > 0 && fps.isFinite ? fps : 30
        let maxF = max(1, Int((scene.duration * safeFPS).rounded()))
        let currentF = min(max(0, Int((viewTime * safeFPS).rounded())), maxF)
        soundStudio.rangeFPS = safeFPS
        if isStart {
            let clampedStart = min(currentF, maxF - 1)
            soundStudio.rangeStartFrame = clampedStart
            if let hi = soundStudio.rangeEndFrameExclusive, hi <= clampedStart {
                soundStudio.rangeEndFrameExclusive = min(maxF, clampedStart + max(1, Int(safeFPS.rounded())))
            } else if soundStudio.rangeEndFrameExclusive == nil {
                soundStudio.rangeEndFrameExclusive = maxF
            }
            flash("Range start f\(clampedStart)")
        } else {
            let clampedEnd = max(1, min(currentF, maxF))
            soundStudio.rangeEndFrameExclusive = clampedEnd
            if let lo = soundStudio.rangeStartFrame, lo >= clampedEnd {
                soundStudio.rangeStartFrame = max(0, clampedEnd - max(1, Int(safeFPS.rounded())))
            } else if soundStudio.rangeStartFrame == nil {
                soundStudio.rangeStartFrame = 0
            }
            flash("Range end f\(clampedEnd)")
        }
    }

    func clearSoundRange() {
        guard moment.pinnedPassage == nil else { return }
        soundStudio.rangeStartFrame = nil
        soundStudio.rangeEndFrameExclusive = nil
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

    // MARK: - Matched-Loudness A/B Comparison

    func effectiveCompareWindow() -> ClosedRange<Double> {
        if moment.savedComparison != nil, let window = moment.reviewWindow { return window }
        let dur = max(0.05, scene.duration)
        if let r = soundStudio.range {
            let lo = max(0, min(dur, r.startSeconds))
            let hi = max(lo, min(dur, r.endSeconds))
            if dur > 180, hi - lo > 30 {
                return lo...min(dur, lo + 30)
            }
            if hi > lo { return lo...hi }
        }
        if loopEnabled, let w = workArea, w.upperBound > w.lowerBound {
            let lo = max(0, min(dur, w.lowerBound))
            let hi = max(lo, min(dur, w.upperBound))
            if dur > 180, hi - lo > 30 {
                return lo...min(dur, lo + 30)
            }
            if hi > lo { return lo...hi }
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
