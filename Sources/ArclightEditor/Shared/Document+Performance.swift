import ArclightCore
import Foundation

struct PhraseFocus: Equatable {
    var key: SoundClipKey
    var index: Int
    let savedOffset: Double
    let savedSpan: Double
}

extension EditorDocument {
    var focusedPerformance: PhraseTimeline? {
        guard soundStudio.active, let focus = soundStudio.performance, let ref = soundRef(focus.key) else { return nil }
        return PhraseTimeline(ref: ref, duration: scene.duration)
    }

    func reconcilePerformance() {
        guard let focus = soundStudio.performance else { return }
        guard let part = focusedPerformance, let nearest = part.nearest(to: time) else {
            closePerformance()
            return
        }
        if !part.visible.contains(where: { $0.id == focus.index }) {
            soundStudio.performance?.index = nearest.id
        }
    }

    @discardableResult
    func cancelPerformancePrint() -> Bool {
        guard soundStudio.printing != nil else { return false }
        soundStudio.printing = nil
        flash("Sound edit cancelled")
        return true
    }

    func openPerformance(_ placement: SoundClipPlacement, event index: Int? = nil) {
        guard let part = placement.performance, soundRef(placement.key) == placement.ref else { return }
        guard
            let event = index.flatMap({ part.events.indices.contains($0) ? part.events[$0] : nil })
                ?? part.nearest(to: time)
        else { flash("All events are outside the clip. Extend its edges first."); return }
        if moment.isPresented { hideMoment() }
        if soundStudio.performance != nil { closePerformance() }
        if !soundStudio.active { setSoundStudioActive(true, framing: .keep) }
        // Both the browser and inspector can enter note editing with the timeline hidden.
        if PrefChanges.shared.read(Pref.timelineVisible) as? Bool == false {
            PrefChanges.shared.write(Pref.timelineVisible, true)
        }
        inspectStudioClip(placement)
        let focus = PhraseFocus(key: placement.key, index: event.id, savedOffset: tlOffset, savedSpan: tlVisible)
        soundStudio.performance = focus
        zoomTween?.invalidate()
        // Leave distinct handles even for a short hit on a long score.
        tlVisible = min(tlVisible, max(3, min(9, 24 * (part.duration(of: event) ?? 0.25))))
        setTimelineOffset(min(max(0, scene.duration - tlVisible + 0.1), event.time - 0.34 * tlVisible))
        selectEvent(event)
    }

    func closePerformance() {
        guard let focus = soundStudio.performance else { return }
        soundStudio.performance = nil
        zoomTween?.invalidate()
        tlVisible = focus.savedSpan
        setTimelineOffset(focus.savedOffset)
        soundStudio.revealClip = focus.key
    }

    func selectEvent(_ event: PhraseTimeline.Event) {
        soundStudio.performance?.index = event.id
        playing = false
        time = clampedTime(event.time)
        if time < tlOffset || time > tlOffset + tlVisible * 0.94 {
            setTimelineOffset(time - tlVisible * 0.34)
        }
    }

    func stepEvent(_ delta: Int) {
        guard let part = focusedPerformance, let focus = soundStudio.performance else { return }
        let events = part.visible
        guard let i = events.firstIndex(where: { $0.id == focus.index }), !events.isEmpty else { return }
        selectEvent(events[(i + delta + events.count) % events.count])
    }

    /// An edit can synthesize up to a minute of stereo. Do the work once on release,
    /// then swap the immutable WAV and its performance in the same undo record.
    @discardableResult
    func editEvent(_ change: PhraseTimeline.Change, in placement: SoundClipPlacement) -> Task<Void, Never>? {
        let key = placement.key
        let ref = placement.ref
        let target = self.target
        let duration = scene.duration
        guard soundStudio.printing == nil else { flash("Finishing the previous sound edit…"); return nil }
        guard target != .none, let part = placement.performance, soundRef(key) == ref,
            placement.clip.sceneDuration == duration, !moment.needsAttention
        else {
            flash("This part changed. Select it again.")
            return nil
        }
        do {
            let updated = try part.applying(change)
            guard updated.phrase != ref.phrase else { return nil }
            playing = false
            guard let phrase = updated.phrase else {
                // A zero-row performance cannot be played. Removing its last event
                // removes just that part, with the original asset preserved for Undo.
                closePerformance()
                edit(grow: false) { scene in
                    switch key {
                    case .reference: scene.audio = nil
                    case .sound(let id): scene.sounds?.removeAll { $0.id == id }
                    case .legacy(let i, _): scene.sounds?.remove(at: i)
                    }
                    if scene.sounds?.isEmpty == true { scene.sounds = nil }
                }
                selectedSound = nil
                flash("Removed the last event and its clip · ⌘Z to undo")
                return nil
            }
            let source = try PerformanceAsset(ref.src, store: store)
            let sample = try phrase.sample.map { try PerformanceAsset($0, store: store) }
            guard PathGuard.isInside(assets, root: url) else { throw ModelError.invalid("Project assets unavailable.") }
            let token = UUID()
            soundStudio.printing = token
            let available = min(
                60,
                max(
                    SceneAudio.info(source.url)?.duration ?? 0,
                    (duration - part.origin) * part.rate,
                    (phrase.dynamics?.last?.first ?? 0) * part.secondsPerUnit * part.rate))
            let render = Task.detached(priority: .userInitiated) {
                try phrase.render(resolvedSample: sample?.url, available: available)
            }
            return Task { @MainActor [weak self] in
                let result = await render.result
                guard let self, soundStudio.printing == token else { return }
                defer { soundStudio.printing = nil }
                do {
                    let audio = try result.get()
                    guard self.target == target, soundRef(key) == ref, scene.duration == duration, !inGesture,
                        !moment.needsAttention, PathGuard.isInside(assets, root: url),
                        try PerformanceAsset(ref.src, store: store) == source,
                        try phrase.sample.map({ try PerformanceAsset($0, store: self.store) }) == sample
                    else { throw ModelError.invalid("The clip changed during rendering. Your other edit was kept.") }
                    let name = try SoundPhrase.printAsset(audio, id: ref.id ?? "performance", store: store)
                    guard
                        let newKey = editSoundClip(
                            key, grow: false,
                            { next in
                                next.src = name
                                next.phrase = phrase
                            })
                    else { return }
                    if soundStudio.performance?.key == key {
                        soundStudio.performance?.key = newKey
                        if case .voice = change {
                            reconcilePerformance()
                        } else if let id = updated.selection, let part = focusedPerformance,
                            part.events.indices.contains(id)
                        {
                            selectEvent(part.events[id])
                        } else {
                            closePerformance()
                        }
                    }
                } catch { flash("Sound edit failed · \(error)") }
            }
        } catch { flash("\(error)"); return nil }
    }

    func editFocusedEvent(_ change: PhraseTimeline.Change) {
        guard let focus = soundStudio.performance, let placement = soundStemLayout().placement(for: focus.key) else {
            return
        }
        editEvent(change, in: placement)
    }
}

/// Re-resolve the project path and verify both the printed clip and any
/// instrument sample before committing a render that ran outside the editor.
private struct PerformanceAsset: Equatable, Sendable {
    let url: URL
    private let revision: AudioFileRevision

    init(_ path: String, store: ProjectStore) throws {
        url = try store.audioAssetURL(path)
        guard let revision = AudioFileRevision(url) else { throw ModelError.invalid("'\(path)' not found in assets/") }
        self.revision = revision
    }
}
