import ArclightCore
import Foundation

struct SoundClipPlacement: Identifiable, Equatable {
    let key: SoundClipKey
    let ref: AudioRef
    let clip: AudioClip
    let peaks: [Float]?
    let role: SoundStemRole
    let isReference: Bool
    let isRoleInferred: Bool
    let isMissingMedia: Bool
    let isMutedByClip: Bool
    let isMutedByStem: Bool
    let isIntensityExcluded: Bool
    var slot: Int

    var id: SoundClipKey { key }
    var displayName: String {
        if isReference { return (ref.src as NSString).lastPathComponent }
        return ref.id ?? (ref.src as NSString).lastPathComponent
    }
    // A printed part can have a long silent lead-in. Keep its actual edit boundaries intact.
    var firstScheduledCue: Double? {
        guard !clip.isLooped, ref.reverse != true else { return nil }
        // Cues on older, unavailable instruments are still useful for seeking.
        if let phrase = ref.phrase {
            let unit = (phrase.bpm.map { 60 / $0 } ?? 1) / (ClipFX(ref)?.rate ?? 1)
            guard unit.isFinite, unit > 0 else { return nil }
            let cues = phrase.notes.compactMap(\.first).map { clip.offset + $0 * unit - clip.trim }
                .filter { $0 >= clip.audibleStart && $0 < clip.audibleEnd }
            if let fx = ClipFX(ref), !fx.automation.isEmpty,
                let cue = cues.filter({ fx.automationGain(at: clip.filePosition(at: $0)) > 0.0001 }).min()
            {
                return cue
            }
            return cues.min()
        }
        return soundRegions.first(where: { $0.lowerBound >= clip.audibleStart && $0.lowerBound < clip.audibleEnd })?
            .lowerBound
    }

    var isAudiblySuppressed: Bool { isMutedByClip || isMutedByStem || isIntensityExcluded }
    var statusText: String? {
        if isMissingMedia { return "Missing media" }
        if isMutedByClip { return "Muted" }
        if isMutedByStem { return "\(role.title) muted" }
        if isIntensityExcluded { return "Excluded at this intensity" }
        return nil
    }
}

struct SoundStemRow: Identifiable {
    let role: SoundStemRole
    let placements: [SoundClipPlacement]
    let expanded: Bool
    let yOffset: CGFloat
    let height: CGFloat

    var id: SoundStemRole { role }

    var showsOverview: Bool { !placements.isEmpty && !expanded }
    var visiblePlacements: [SoundClipPlacement] { expanded ? placements : [] }
    var headerEnd: CGFloat { yOffset + TL.stemRowH }

    func lane(atY y: CGFloat) -> SoundClipPlacement? {
        guard expanded, y >= headerEnd, y < yOffset + height else { return nil }
        let i = Int((y - headerEnd) / TL.stemLaneH)
        return placements.indices.contains(i) ? placements[i] : nil
    }

    func selection(_ key: SoundClipKey?) -> SoundClipPlacement? {
        guard let key else { return nil }
        return placements.first { $0.key == key }
    }

}

struct SoundStemLayout {
    let rows: [SoundStemRow]
    let totalHeight: CGFloat
    let speech: [ClosedRange<Double>]

    func row(for role: SoundStemRole) -> SoundStemRow? {
        rows.first { $0.role == role }
    }

    func row(atY y: CGFloat) -> SoundStemRow? {
        rows.first { y >= $0.yOffset && y < $0.yOffset + $0.height }
    }

    func placement(for key: SoundClipKey) -> SoundClipPlacement? {
        for row in rows {
            if let found = row.placements.first(where: { $0.key == key }) { return found }
        }
        return nil
    }
}

/// Session keys must remain distinct for old files with missing or repeated IDs.
private struct StemSource {
    let key: SoundClipKey
    let ref: AudioRef
    let isRef: Bool

    var role: SoundStemRole { SoundStemRole.resolve(ref.role, isReference: isRef) }

    static func grouped(in scene: Scene, includeReference: Bool) -> [SoundStemRole: [Self]] {
        let sounds = scene.sounds ?? []
        var seen: Set<String> = []
        var repeated: Set<String> = []
        for ref in sounds {
            if let id = ref.id, !seen.insert(id).inserted { repeated.insert(id) }
        }
        var groups: [SoundStemRole: [Self]] = [:]
        func append(_ key: SoundClipKey, _ ref: AudioRef, reference: Bool = false) {
            let source = StemSource(key: key, ref: ref, isRef: reference)
            groups[source.role, default: []].append(source)
        }
        if includeReference, let audio = scene.audio { append(.reference, audio, reference: true) }
        for (index, ref) in sounds.enumerated() {
            if let id = ref.id, !id.isEmpty, !repeated.contains(id) {
                append(.sound(id: id), ref)
            } else {
                append(.legacy(index: index, src: ref.src), ref)
            }
        }
        return groups
    }
}

extension EditorDocument {
    /// Keep occupied tracks together in Sound, preserving role order within each section.
    /// One named lane per source, in scene order. A move, trim or late-arriving waveform
    /// must never change the track under the pointer.
    func soundStemLayout(includeReference: Bool = true, onLoad: @escaping () -> Void = {}) -> SoundStemLayout {
        let groups = StemSource.grouped(in: scene, includeReference: includeReference)
        let speech = AudioFileCache.shared.speech(in: scene, assets: assets, onLoad: onLoad)
        var rows: [SoundStemRow] = []
        var cursorY: CGFloat = 0
        let hideEmpty = soundStudio.active && !soundStudio.showEmptyStems
        for role in SoundStemRole.ordered {
            let roleItems = groups[role] ?? []
            if hideEmpty && roleItems.isEmpty { continue }
            let stemMuted = scene.stemMix(for: role)?.isMuted == true
            let placements = roleItems.enumerated().map { slot, item -> SoundClipPlacement in
                let url = SceneAudio.url(item.ref, assets: assets)
                let entry = AudioFileCache.shared.entry(url, onLoad: onLoad)
                if entry?.peaks == nil { _ = StemPeakUpdates.shared.generation }
                let duration = entry?.info.duration ?? (max(0.25, item.ref.length ?? 1) + (item.ref.trim ?? 0))
                let clip = AudioClip(
                    item.ref, fileDuration: duration, sceneDuration: scene.duration,
                    speech: item.isRef || entry == nil ? [] : speech)
                return SoundClipPlacement(
                    key: item.key,
                    ref: item.ref,
                    clip: clip,
                    peaks: entry?.peaks,
                    role: role,
                    isReference: item.isRef,
                    isRoleInferred: !SoundStemRole.isKnown(item.ref.role),
                    isMissingMedia: entry == nil,
                    isMutedByClip: item.ref.mute == true,
                    isMutedByStem: stemMuted,
                    isIntensityExcluded: !item.isRef && !scene.includesSound(item.ref),
                    slot: slot
                )
            }

            let expanded = soundStudio.expandedStems.contains(role) && !placements.isEmpty
            let rowHeight = TL.stemRowH + (expanded ? TL.stemLaneH * CGFloat(placements.count) : 0)
            rows.append(
                SoundStemRow(
                    role: role, placements: placements, expanded: expanded, yOffset: cursorY, height: rowHeight))
            cursorY += rowHeight
        }

        return SoundStemLayout(rows: rows, totalHeight: cursorY, speech: speech)
    }
}

extension AudioRef {
    mutating func trimEdge(of clip: AudioClip, leading: Bool, to time: Double, fps: Double) {
        let minimum = min(1 / fps, max(0, clip.end - clip.start))
        if leading {
            let start = clip.trimmedStart(to: time, minLength: minimum)
            offset = start.offset
            trim = max(0, start.trim)
            if clip.length != nil { length = max(minimum, clip.end - start.offset) }
        } else {
            let target = max(minimum, time - clip.start)
            length = clip.isLooped ? target : min(clip.fileDuration - clip.trim, target)
            if let length, length <= 0 { self.length = nil }
        }
    }
}
