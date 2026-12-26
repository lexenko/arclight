import AppKit
import ArclightCore
import SwiftUI

struct SoundStemTracksView: View {
    private struct StackPick {
        let role: SoundStemRole
        let time: Double
        let cursor: CGPoint?
    }

    let doc: EditorDocument
    let layout: SoundStemLayout
    let width: CGFloat
    let minimumHeight: CGFloat
    @Environment(\.notePresenter) private var notes

    private struct SoundPress {
        let placement: SoundClipPlacement
        let hit: PerformanceGrid.Hit
        let grid: PerformanceGrid
        var draft: PhraseTimeline.Event?
    }

    // One pointer can own only one interaction. The stack popover outlives the press.
    private enum Drag {
        case passage(PassageDrag)
        case performance(SoundPress)
        case stack(StackPick)
        case scrub
        case clip(SoundClipDrag)
    }

    @State private var drag: Drag?
    @State private var press = PressTracker()
    @State private var stack: StackPick?
    @State private var showStack = false
    @State private var hoveringStack = false
    @State private var hoverKey: SoundClipKey?
    @State private var hoverHit: SoundClipHit = .none

    private var activeClip: SoundClipDrag? {
        guard case .clip(let clip) = drag else { return nil }
        return clip
    }

    private var preview: (key: SoundClipKey, event: PhraseTimeline.Event)? {
        guard case .performance(let event) = drag, let draft = event.draft else { return nil }
        return (event.placement.key, draft)
    }

    private var selectedKey: SoundClipKey? {
        doc.soundClipKey(forSelection: doc.moment.auditionClip ?? doc.selectedSound)
    }

    var body: some View {
        let map = TimeMap(doc: doc, width: width)
        let totalH = max(layout.totalHeight, minimumHeight)
        SoundStemCanvas(
            doc: doc, layout: layout, map: map, width: width, selectedKey: selectedKey, hoverKey: hoverKey,
            drag: activeClip, preview: preview
        )
        .frame(width: width, height: totalH)
        .overlay(TimelineInk.Playhead(clock: doc.clock, map: map))
        .clipped()
        .contentShape(Rectangle())
        .onContinuousHover { phase in
            guard activeClip == nil else { return }
            if case .active(let point) = phase {
                hoveringStack = isStack(at: point, map: map)
                let hit = resolveHit(at: point, map: map)
                hoverKey = hit?.placement.key
                hoverHit = hit?.hit ?? .none
            } else {
                hoveringStack = false
                hoverKey = nil
                hoverHit = .none
            }
        }
        .cursor(currentCursor)
        .help(
            layout.rows.isEmpty
                ? "Drag to scrub · Shift-drag to select a passage · Right-click for sound options"
                : hoveringStack
                    ? "Click to pick a clip here · Drag to scrub · Shift-drag to select a passage"
                    : "Click a note or hit to edit it. Drag it to move. Drag the waveform to move the whole clip. Shift-drag for a passage."
        )
        .fastPopover(isPresented: $showStack, edge: .top, align: .center, cursor: stack?.cursor) {
            if let stack, let row = layout.row(for: stack.role) {
                SoundStemOverflowPicker(doc: doc, row: row, at: stack.time) { showStack = false }
            }
        }
        .timelineContext(at: { contextTarget(at: $0, map: map) }) { ctxTarget, dismiss in
            if let p = ctxTarget.placement {
                SoundStudioClipContextMenu(
                    doc: doc, placement: p, time: ctxTarget.time, notes: notes, dismiss: dismiss)
            } else {
                let target = doc.makeSoundTimelineTarget(at: ctxTarget.time, stem: ctxTarget.role)
                if doc.soundStudio.range != nil { TimelineMomentAction(doc: doc, target: .passage, dismiss: dismiss) }
                SoundAIActionMenu(doc: doc, target: target, dismiss: dismiss)
                PopoverMenuDivider()
                PopoverMenuRow(title: "Import into \(ctxTarget.role.title)…", symbol: "plus") {
                    dismiss()
                    doc.importSound(role: ctxTarget.role)
                }
            }
        }
        .gesture(
            DragGesture(minimumDistance: 0)
                .onChanged { g in handleDragChanged(g, map: map) }
                .onEnded { _ in handleDragEnded() }
        )
        .onDisappear { cancelGestureIfNeeded() }
    }

    private func contextTarget(
        at point: CGPoint, map: TimeMap
    ) -> (placement: SoundClipPlacement?, role: SoundStemRole, time: Double) {
        let row = layout.row(atY: point.y)
        let role = row?.role ?? .sfx
        let t = map.t(point.x)
        if let hit = resolveHit(at: point, map: map) {
            return (hit.placement, hit.placement.role, t)
        }
        // The overview is a stack. Never direct an arbitrary clip underneath the pointer.
        if let row, point.y < row.headerEnd {
            let clips = row.placements.filter { $0.containsPlayhead(t) }
            if let p = clips.count == 1 ? clips.first : clips.first(where: { $0.key == selectedKey }) {
                return (p, role, t)
            }
        }
        return (nil, role, t)
    }

    private var currentCursor: NSCursor {
        if case .passage = drag { return .crosshair }
        if hoveringStack { return .pointingHand }
        let active = press.dragging ? activeClip?.hit : nil
        switch active ?? hoverHit {
        case .gain: return .resizeUpDown
        case .fadeIn, .fadeOut, .trimIn, .trimOut: return .resizeLeftRight
        case .body: return active == nil ? .pointingHand : .closedHand
        case .none: return .arrow
        }
    }

    private func isStack(at point: CGPoint, map: TimeMap) -> Bool {
        guard let row = layout.row(atY: point.y), point.y < row.headerEnd else { return false }
        let time = map.t(point.x)
        return row.placements.contains { $0.containsPlayhead(time) }
    }

    private func resolveHit(
        at point: CGPoint, map: TimeMap
    ) -> (placement: SoundClipPlacement, box: CGRect, hit: SoundClipHit)? {
        guard let row = layout.row(atY: point.y) else { return nil }
        guard let p = row.lane(atY: point.y) else { return nil }
        let box = SoundClipGeometry.box(for: p, in: row, map: map)
        let showHandles = p.key == selectedKey || p.key == hoverKey
        let hit = SoundClipGeometry.hitTest(point, placement: p, box: box, map: map, showHandles: showHandles)
        return hit == .none ? nil : (p, box, hit)
    }

    private func startDrag(_ g: DragGesture.Value, map: TimeMap) -> Drag {
        endEditing()
        let point = g.startLocation
        if (NSApp.currentEvent?.modifierFlags ?? NSEvent.modifierFlags).contains(.shift) {
            return .passage(.selection(at: point.x, doc: doc, map: map))
        }
        if let row = layout.row(atY: point.y) {
            doc.soundStudio.focusedStem = row.role
            if isStack(at: point, map: map) {
                let cursor = NSApp.currentEvent.flatMap { $0.window?.convertPoint(toScreen: $0.locationInWindow) }
                return .stack(StackPick(role: row.role, time: map.t(point.x), cursor: cursor))
            }
        }
        guard let target = resolveHit(at: point, map: map) else {
            doc.scrub(to: map.t(g.location.x), tolerance: map.snapTolerance)
            return .scrub
        }
        let p = target.placement
        if let grid = p.grid(in: target.box, map: map), grid.rect.contains(point), let hit = grid.hit(point) {
            return .performance(SoundPress(placement: p, hit: hit, grid: grid))
        }
        doc.inspectStudioClip(p, reveal: false)
        doc.beginGesture()
        return .clip(SoundClipDrag(key: p.key, hit: target.hit, baseClip: p.clip, baseBox: target.box))
    }

    private func handleDragChanged(_ g: DragGesture.Value, map: TimeMap) {
        guard let current = drag else {
            press.begin()
            stack = nil
            drag = startDrag(g, map: map)
            return
        }
        let moved = press.update(g.translation)
        switch current {
        case .passage(let passage):
            guard moved else { return }
            doc.playing = false
            passage.update(g, doc: doc, map: map)
        case .performance(var event):
            guard moved else { return }
            event.draft = event.grid.drag(
                event.hit, by: g.translation, fps: doc.fps,
                snap: doc.snapping && !NSEvent.modifierFlags.contains(.option))
            drag = .performance(event)
        case .stack where !moved: return
        case .stack, .scrub:
            drag = .scrub
            doc.scrub(to: map.t(g.location.x), tolerance: map.snapTolerance)
        case .clip(var clip):
            guard moved else { return }
            clip.update(
                translation: g.translation, location: g.location, map: map,
                bypassSnap: NSEvent.modifierFlags.contains(.option), doc: doc)
            drag = .clip(clip)
        }
    }

    private func handleDragEnded() {
        let moved = press.dragging
        _ = press.end()
        defer { drag = nil }
        switch drag {
        case .passage: PassageDrag.commit(doc)
        case .performance(let event):
            if let draft = event.draft {
                doc.inspectStudioClip(event.placement, reveal: false)
                doc.editEvent(.update(draft), in: event.placement)
            } else {
                doc.openPerformance(event.placement, event: event.hit.event.id)
            }
        case .stack(let selection):
            guard let row = layout.row(for: selection.role) else { return }
            let clips = row.placements.filter { $0.containsPlayhead(selection.time) }
            if clips.count == 1, let clip = clips.first {
                doc.inspectStudioClip(clip)
            } else if !clips.isEmpty {
                stack = selection
                showStack = true
            }
        case .scrub: doc.publishTime()
        case .clip(let clip):
            doc.endGesture()
            if moved, let readout = clip.readout { doc.flash(readout) }
        case nil: break
        }
    }

    private func cancelGestureIfNeeded() {
        if case .clip = drag { doc.endGesture() }
        if case .passage = drag { doc.timelineUI.passageDraft = nil }
        drag = nil
        stack = nil
        showStack = false
        _ = press.end()
    }
}
