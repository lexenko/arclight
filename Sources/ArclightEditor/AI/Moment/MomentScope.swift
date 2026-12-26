import ArclightCore
import Foundation

/// The model only addresses numbered targets. Mapping back to an editor ID and
/// determining which fields can change are both responsibilities of the host.
struct MomentScope: Equatable, Sendable {
    /// Layer and clip IDs have separate namespaces. Keep that distinction even if
    /// the filmmaker happened to give a layer and its sound the same name.
    struct Key: Hashable, Sendable {
        let id: String
        let role: SoundStemRole?
    }

    struct Target: Equatable, Sendable {
        let id: String
        let name: String
        let span: ClosedRange<Double>
        var firstCue: Double?
        var role: SoundStemRole?
        var key: Key { Key(id: id, role: role) }
        var label: String { role == .music ? "Score" : role == .sfx ? "Foley" : "Layer" }
        var symbol: String { role == .music ? "music.note" : role == .sfx ? "waveform" : "square.on.square" }
        var cue: Double { firstCue ?? span.lowerBound }
    }

    struct Protected: Equatable, Sendable {
        let name: String
        let reason: String
        var wholeClip: SoundTimelineRange?
        var clipID: String?
        var includesTail = false
    }

    enum Kind: Equatable, Sendable {
        case layer
        case unmarked
        case passage(SoundTimelineRange)

        var isSound: Bool { self != .layer }
    }

    let kind: Kind
    var editable: [Target] = []
    var protected: [Protected] = []
    var hint: String?

    var window: ClosedRange<Double>? {
        switch kind {
        case .layer:
            if let start = editable.map({ $0.span.lowerBound }).min(),
                let end = editable.map({ $0.span.upperBound }).max()
            {
                start...end
            } else {
                nil
            }
        case .unmarked: nil
        case .passage(let range): range.closedRange
        }
    }

    var hasPicture: Bool { editable.contains { $0.role == nil } }
    var hasAudio: Bool { editable.contains { $0.role != nil } }
    var mixed: Bool { hasPicture && hasAudio }

    var title: String {
        if mixed {
            let layers = editable.filter { $0.role == nil }.count
            let sounds = editable.count - layers
            return "\(layers) \(layers == 1 ? "layer" : "layers") + \(sounds) \(sounds == 1 ? "sound" : "sounds")"
        }
        switch kind {
        case .layer:
            return editable.count > 1 ? "\(editable.count) layers" : editable.first?.name ?? "Select layers"
        case .unmarked: return "Choose a clip or passage"
        case .passage:
            if editable.isEmpty { return "No editable clips" }
            return editable.count == 1 ? editable[0].name : "\(editable.count) clips"
        }
    }

    var timeLabel: String {
        guard let window else { return "" }
        return TransportBar.timecode(window.lowerBound) + " – " + TransportBar.timecode(window.upperBound)
    }

    func excluding(_ ids: Set<String>) -> Self {
        var result = self
        result.editable.removeAll { ids.contains($0.id) }
        return result
    }
}

extension EditorDocument {
    func momentScope() -> MomentScope {
        if let targets = moment.picked { return explicitScope(targets) }
        if soundStudio.active || selectedSound != nil { return timelineSoundScope() }
        return layerScope(selectedLayerIds)
    }

    private func layerScope(_ selected: [String]) -> MomentScope {
        var scope = MomentScope(kind: .layer)
        let counts = Dictionary(grouping: scene.nodes, by: \.id)
        let parents = Set(scene.nodes.compactMap(\.parent))
        for id in selected {
            guard let node = counts[id]?.first else { continue }
            let name = node.name ?? id
            let start = max(0, node.start ?? 0)
            let end = min(scene.duration, node.end ?? scene.duration)
            let reason: String?
            if counts[id]?.count != 1 {
                reason = "Shared layer ID"
            } else if isLocked(id) {
                reason = "Locked layer or parent"
            } else if node.type == "group" || node.type == "light" || parents.contains(id) {
                reason = "Affects other layers"
            } else if end <= start {
                reason = "Outside scene"
            } else {
                reason = nil
            }
            if let reason {
                scope.protected.append(.init(name: name, reason: reason))
            } else {
                scope.editable.append(.init(id: id, name: name, span: start...end))
            }
        }
        if scope.editable.isEmpty {
            scope.hint = "Choose one or more layers and sounds, even if they happen at different times."
        }
        return scope
    }

    /// The picker is opt-in. Dragging out a passage on the ruler still selects
    /// only contained Foley. It cannot inadvertently unlock the score.
    func availableMomentTargets(role: SoundStemRole?) -> MomentScope {
        guard let role else { return layerScope(scene.nodes.map(\.id)) }
        let range = SoundTimelineRange(
            startFrame: 0, endFrameExclusive: max(1, Int((scene.duration * fps).rounded())), fps: fps)
        return soundScope(soundStemLayout().row(for: role)?.placements ?? [], range: range)
    }

    private func explicitScope(_ keys: Set<MomentScope.Key>) -> MomentScope {
        let layers = layerScope(scene.nodes.map(\.id).filter { keys.contains(.init(id: $0, role: nil)) })
        let sounds = keys.filter { $0.role != nil }
        if sounds.isEmpty { return layers }
        let layout = soundStemLayout()
        let chosen = [SoundStemRole.sfx, .music].flatMap { layout.row(for: $0)?.placements ?? [] }.filter { p in
            guard let id = p.key.selectionId else { return false }
            return keys.contains(.init(id: id, role: p.role))
        }
        let last = max(1, Int((scene.duration * fps).rounded()))
        var start = layers.editable.map(\.span.lowerBound).min() ?? scene.duration
        var end = layers.editable.map(\.span.upperBound).max() ?? 0
        for p in chosen {
            start = min(start, p.clip.audibleStart)
            end = max(end, p.clip.audibleEnd)
            if let room = scene.room, room.effectiveMix > 0,
                RoomBus.effectiveSend(for: p.ref, isReference: false) > 0
            {
                end = scene.duration
            }
        }
        let range = SoundTimelineRange(
            startFrame: max(0, min(last - 1, Int((start * fps).rounded(.down)))),
            endFrameExclusive: min(last, Int((end * fps).rounded(.up))), fps: fps)
        var scope = soundScope(chosen, range: range)
        scope.editable = layers.editable + scope.editable
        scope.protected += layers.protected
        if !scope.editable.isEmpty { scope.hint = nil }
        return scope
    }

    private func timelineSoundScope() -> MomentScope {
        let layout = soundStemLayout()
        let marked = soundStudio.active ? soundStudio.range : nil
        let selected = soundClipKey(forSelection: selectedSound).flatMap { layout.placement(for: $0) }
        // Never substitute different clips near the playhead for a missing or ambiguous selection.
        guard
            let range = marked
                ?? selected.map({ SoundTimelineRange.enclosing($0.clip, fps: fps, duration: scene.duration) })
        else {
            return MomentScope(
                kind: .unmarked,
                hint: "Choose layers and sounds, or Shift-drag on the ruler to include complete Foley clips.")
        }
        let clips = layout.row(for: .sfx)?.placements ?? []
        return soundScope(marked == nil ? [selected].compactMap { $0 } : clips, range: range)
    }

    private func soundScope(_ candidates: [SoundClipPlacement], range: SoundTimelineRange) -> MomentScope {
        var scope = MomentScope(kind: .passage(range))
        let maxFrame = max(1, Int((scene.duration * fps).rounded()))
        for item in candidates {
            let clip = item.clip
            guard clip.audibleStart < range.endSeconds, clip.audibleEnd > range.startSeconds else { continue }
            let name = item.displayName
            let reason: String?
            if item.isReference || (item.role != .sfx && item.role != .music) {
                reason = "Protected audio"
            } else if item.ref.role != item.role.rawValue {
                reason = "Assign Foley first"
            } else if item.key.selectionId == nil {
                reason = "Needs a unique ID"
            } else if let status = item.statusText {
                reason = status
            } else if clip.isLooped {
                reason = "Looping clip"
            } else if clip.gain <= 0 || scene.effectiveStemGain(for: item.ref, isReference: false) <= 0 {
                reason = "Silent"
            } else if clip.audibleEnd <= clip.audibleStart {
                reason = "Outside scene"
            } else if let room = scene.room, room.effectiveMix > 0,
                RoomBus.effectiveSend(for: item.ref, isReference: false) > 0, range.endFrameExclusive < maxFrame
            {
                var expanded = SoundTimelineRange.enclosing(clip, fps: fps, duration: scene.duration)
                expanded.endFrameExclusive = maxFrame
                scope.protected.append(
                    .init(
                        name: name, reason: "Room tail beyond passage",
                        wholeClip: expanded, clipID: item.key.selectionId, includesTail: true))
                continue
            } else if !range.containsClip(clip, duration: scene.duration) {
                scope.protected.append(
                    .init(
                        name: name, reason: "Crosses boundary",
                        wholeClip: .enclosing(clip, fps: fps, duration: scene.duration), clipID: item.key.selectionId))
                continue
            } else {
                reason = nil
            }
            if let reason {
                scope.protected.append(.init(name: name, reason: reason))
            } else if let id = item.key.selectionId {
                scope.editable.append(
                    .init(
                        id: id, name: name, span: clip.audibleStart...clip.audibleEnd, firstCue: item.firstScheduledCue,
                        role: item.role)
                )
            }
        }
        if scope.editable.isEmpty {
            if scope.protected.contains(where: { $0.wholeClip != nil }) {
                scope.hint =
                    "Only complete clips can change. Expand the passage to include a clip or adjust the markers."
            } else {
                scope.hint = "Choose an audible Foley or score clip, or Shift-drag across complete Foley clips."
            }
        }
        return scope
    }
}

extension SoundTimelineRange {
    /// Compare the actual half-open sample bounds, including the final partial frame.
    func containsClip(_ clip: AudioClip, duration: Double) -> Bool {
        let end = endFrameExclusive >= Int((duration * fps).rounded()) ? duration : endSeconds
        return clip.audibleStart >= startSeconds && clip.audibleEnd <= end
    }
}
