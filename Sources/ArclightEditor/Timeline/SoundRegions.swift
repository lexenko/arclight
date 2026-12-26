import ArclightCore
import Foundation

extension SoundClipPlacement {
    /// For recordings there are no notes to recover. The cached peaks are maxima over
    /// every sample in both channels, so runs of zero buckets can safely be skipped.
    /// Never infer silence by throwing away a quiet tail, a fade or a room bed.
    var soundRegions: [Range<Double>] {
        guard !isReference, role == .sfx, ref.phrase == nil, !clip.isLooped,
            clip.fileDuration.isFinite, clip.fileDuration > 0, clip.end > clip.start,
            let peaks, !peaks.isEmpty
        else { return [] }
        let step = clip.fileDuration / Double(peaks.count)
        guard step <= 0.025 else { return [] }
        let origin = clip.offset - clip.trim
        var regions: [Range<Double>] = []
        var first: Double?
        var end = 0.0
        for i in peaks.indices where peaks[i] > 0 {
            let t = origin + Double(i) * step
            if t + step <= clip.start || t >= clip.end { continue }
            if let start = first, t - end >= 0.12 {
                regions.append(start..<end)
                first = nil
            }
            if first == nil { first = max(clip.start, t) }
            end = min(clip.end, t + step)
        }
        if let first, first < end { regions.append(first..<end) }
        return regions
    }

    var separatedClips: [Range<Double>] {
        guard clip.fadeIn == 0, clip.fadeOut == 0, case .sound = key else { return [] }
        let regions = soundRegions
        guard (2...64).contains(regions.count) else { return [] }
        return regions.map { max(clip.start, $0.lowerBound - 0.018)..<min(clip.end, $0.upperBound + 0.025) }
    }

    func canSplit(at t: Double) -> Bool {
        guard !isReference, !isMissingMedia, case .sound = key, ref.phrase == nil,
            !clip.isLooped, t.isFinite
        else { return false }
        return t > clip.audibleStart + max(0.01, clip.fadeIn)
            && t < clip.audibleEnd - max(0.01, clip.fadeOut)
    }
}

extension EditorDocument {
    /// Non-destructive edits to a recording share one immutable processed source.
    /// Keep its source clock (including automation) and the existing clip's identity.
    func splitRecording(_ p: SoundClipPlacement, at time: Double? = nil) {
        guard case .sound(let id) = p.key, let sounds = scene.sounds,
            let index = sounds.firstIndex(where: { $0.id == id }), sounds[index] == p.ref,
            let current = soundStemLayout().placement(for: p.key), current.clip == p.clip
        else {
            flash("The clip changed. Select it again.")
            return
        }
        let regions: [Range<Double>]
        if let time {
            guard current.canSplit(at: time) else { return }
            regions = [p.clip.start..<time, time..<p.clip.end]
        } else {
            regions = current.separatedClips
        }
        guard regions.count > 1 else { return }
        var result = [AudioRef]()
        for (i, range) in regions.enumerated() {
            var r = p.ref
            if i > 0 {
                r.id = SceneOps.uniqueSoundId(id, in: sounds + result)
                r.fadeIn = nil
            }
            if i < regions.count - 1 { r.fadeOut = nil }
            r.offset = range.lowerBound
            // SceneMix rounds the destination and source starts independently. Carry
            // their exact frame difference through a split at a sub-frame offset.
            if range.lowerBound >= 0 {
                let base = p.clip.audibleStart
                let source = (p.clip.filePosition(at: base) * Stereo.rate).rounded()
                let frames = (range.lowerBound * Stereo.rate).rounded() - (base * Stereo.rate).rounded()
                r.trim = max(0, (source + frames) / Stereo.rate)
            } else {
                r.trim = max(0, p.clip.filePosition(at: range.lowerBound))
            }
            r.length = range.upperBound - range.lowerBound
            result.append(r)
        }
        playing = false
        edit(grow: false) { $0.sounds?.replaceSubrange(index...index, with: result) }
        soundStudio.expandedStems.insert(p.role)
        selectSoundClip(p.key)
        soundStudio.revealClip = p.key
        flash("Split into \(result.count) clips · ⌘Z to undo")
    }
}
