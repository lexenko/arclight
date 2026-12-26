import ArclightCore
import Foundation

/// The model only addresses numbered targets. Mapping back to an editor ID and
/// determining which fields can change are both responsibilities of the host.
struct MomentScope: Equatable, Sendable {
    struct Target: Identifiable, Equatable, Sendable {
        let id: String
        let name: String
        let span: ClosedRange<Double>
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
        case foley(SoundTimelineRange)

        var isSound: Bool { self != .layer }
    }

    let kind: Kind
    var editable: [Target] = []
    var protected: [Protected] = []
    var hint: String?

    var window: ClosedRange<Double>? {
        switch kind {
        case .layer: editable.first?.span
        case .unmarked: nil
        case .foley(let range): range.closedRange
        }
    }

    var title: String {
        switch kind {
        case .layer: return editable.first?.name ?? "Select a layer"
        case .unmarked: return "Choose a clip or passage"
        case .foley:
            if editable.isEmpty { return "No editable clips" }
            return editable.count == 1 ? editable[0].name : "\(editable.count) clips in range"
        }
    }

    var timeLabel: String {
        guard let window else { return "" }
        return TransportBar.timecode(window.lowerBound) + " – " + TransportBar.timecode(window.upperBound)
    }

    func excluding(_ ids: Set<String>) -> Self {
        guard kind.isSound else { return self }
        var result = self
        result.editable.removeAll { ids.contains($0.id) }
        return result
    }
}

extension EditorDocument {
    func momentScope() -> MomentScope {
        if soundStudio.active || selectedSound != nil { return foleyScope() }
        var scope = MomentScope(kind: .layer)
        let selected = selectedLayerIds
        guard selected.count == 1, let id = selected.first, let node = scene.node(id) else {
            scope.hint = "Select one layer to change its motion, or open Sound Studio to revise a Foley passage."
            return scope
        }
        let name = node.name ?? id
        let spanStart = max(0, node.start ?? 0)
        let spanEnd = min(scene.duration, node.end ?? scene.duration)
        let reason: String?
        if isLocked(id) {
            reason = "Locked layer or parent"
        } else if scene.nodes.filter({ $0.id == id }).count != 1 {
            reason = "Shared layer ID"
        } else if node.type == "group" || node.type == "light" || scene.nodes.contains(where: { $0.parent == id }) {
            reason = "Affects other layers"
        } else if spanEnd <= spanStart {
            reason = "Outside scene"
        } else {
            reason = nil
        }
        if let reason {
            scope.protected.append(.init(name: name, reason: reason))
            scope.hint = "Choose one unlocked picture layer to preview a change."
        } else {
            scope.editable = [.init(id: id, name: name, span: spanStart...spanEnd)]
        }
        return scope
    }

    private func foleyScope() -> MomentScope {
        let layout = soundStemLayout()
        let maxFrame = max(1, Int((scene.duration * fps).rounded()))
        let marked = soundStudio.active ? soundStudio.range : nil
        let selected = soundClipKey(forSelection: selectedSound).flatMap { layout.placement(for: $0) }
        // Never substitute different clips near the playhead for a missing or ambiguous selection.
        guard
            let range = marked
                ?? selected.map({ SoundTimelineRange.enclosing($0.clip, fps: fps, duration: scene.duration) })
        else {
            return MomentScope(
                kind: .unmarked,
                hint: "Select one Foley clip or Shift-drag on the ruler to include several complete clips.")
        }
        var scope = MomentScope(kind: .foley(range))
        let clips = layout.row(for: .sfx)?.placements ?? []
        let candidates = marked == nil ? [selected].compactMap { $0 } : clips
        for item in candidates {
            let clip = item.clip
            guard clip.audibleStart < range.endSeconds, clip.audibleEnd > range.startSeconds else { continue }
            let name = item.displayName
            let reason: String?
            if item.isReference || item.role != .sfx || item.ref.phrase != nil {
                reason = "Protected audio"
            } else if item.ref.role != SoundStemRole.sfx.rawValue {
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
                scope.editable.append(.init(id: id, name: name, span: clip.audibleStart...clip.audibleEnd))
            }
        }
        if scope.editable.isEmpty {
            if scope.protected.contains(where: { $0.wholeClip != nil }) {
                scope.hint =
                    "Only complete clips can change. Expand the passage to include a clip or adjust the markers."
            } else {
                scope.hint = "Select an audible Foley clip or Shift-drag across a complete clip on the ruler."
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
