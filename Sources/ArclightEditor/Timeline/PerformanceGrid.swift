import ArclightCore
import SwiftUI

/// The arrangement and the detailed pitch view use the same scene clock and event IDs.
struct PerformanceGrid {
    enum Handle { case move, leading, trailing }
    struct Hit {
        let event: PhraseTimeline.Event
        let handle: Handle
    }

    let part: PhraseTimeline
    let rect: CGRect
    let map: TimeMap
    let compact: Bool
    let low: Int
    let high: Int
    let step: CGFloat
    let events: [PhraseTimeline.Event]

    init(_ part: PhraseTimeline, rect: CGRect, map: TimeMap, compact: Bool) {
        self.part = part
        self.rect = rect
        self.map = map
        self.compact = compact
        events = part.visible
        let pitches = events.map(\.pitch)
        let low = Int(floor(pitches.min() ?? 0))
        let high = Int(ceil(pitches.max() ?? 0))
        let extra = max(0, ((compact ? 3 : 8) - (high - low)) / 2)
        self.low = low - extra
        self.high = high + extra
        step = rect.height / CGFloat(high - low + 2 * extra + 1)
    }

    func y(_ pitch: Double) -> CGFloat {
        rect.midY - (pitch - Double(high + low) / 2) * step
    }

    func pitch(at y: CGFloat) -> Double {
        let pitch = (Double(high + low) / 2 - (y - rect.midY) / step).rounded()
        let allowed = part.instrument.pitchRange
        return min(allowed.upperBound, max(allowed.lowerBound, pitch))
    }

    func box(_ e: PhraseTimeline.Event) -> CGRect {
        let left = map.x(e.time)
        let gate = part.duration(of: e)
        let span = min(part.bounds.upperBound - e.time, gate ?? 0)
        let width = max(compact ? 5 : gate == nil ? 13 : 8, map.pps * span)
        let h = compact ? min(8, max(part.instrument.pitched ? 3.5 : 5, step * 0.9)) : min(21, max(6, step - 2))
        return CGRect(x: left, y: y(e.pitch) - h / 2, width: width, height: h)
    }

    func hit(_ point: CGPoint, selected: Int? = nil) -> Hit? {
        // Resolve densely spaced notes by pitch and proximity to their attack.
        var closest: (event: PhraseTimeline.Event, distance: CGFloat)?
        for e in events {
            let b = box(e)
            guard b.insetBy(dx: -2, dy: compact ? -2 : -3).contains(point) else { continue }
            let score = abs(point.y - b.midY) * 4 + min(10, abs(point.x - b.minX)) - (e.id == selected ? 1 : 0)
            if closest == nil || score < closest!.distance { closest = (e, score) }
        }
        guard let e = closest?.event else { return nil }
        let b = box(e)
        if !compact && b.width >= 18 && point.x - b.minX < 5 && part.duration(of: e) != nil {
            return Hit(event: e, handle: .leading)
        }
        if !compact && b.width >= 11 && b.maxX - point.x < 5 { return Hit(event: e, handle: .trailing) }
        return Hit(event: e, handle: .move)
    }

    func drag(_ hit: Hit, by delta: CGSize, fps: Double, snap: Bool) -> PhraseTimeline.Event {
        var e = hit.event
        let dt = Double(delta.width / map.pps)
        let end = e.time + (part.duration(of: e) ?? 0)
        let first = part.bounds.lowerBound
        let last = part.bounds.upperBound
        let minGate = min(0.015, 0.5 / fps)
        func shift(_ t: Double) -> Double {
            guard abs(delta.width) > 1 else { return t }
            return snap ? ((t + dt) * fps).rounded() / fps : t + dt
        }
        switch hit.handle {
        case .move:
            e.time = max(first, min(max(e.time, last - minGate), shift(e.time)))
            if !compact {
                let range = part.instrument.pitchRange
                e.pitch = min(
                    range.upperBound, max(range.lowerBound, e.pitch - (Double(delta.height / step)).rounded()))
            }
        case .leading:
            e.time = max(first, end - 60 * part.secondsPerUnit, min(last - minGate, end - minGate, shift(e.time)))
            e.gate = end - e.time
        case .trailing:
            e.gate = min(60 * part.secondsPerUnit, max(minGate, min(last, shift(end)) - e.time))
        }
        return e
    }

    func draw(
        _ ctx: GraphicsContext, tint: Color, selected: Int? = nil,
        preview: PhraseTimeline.Event? = nil, dim: Bool = false
    ) {
        var ink = ctx
        // A moved note can extend the old printed file. Keep the draft in
        // view while dragging beyond the former end of its clip.
        let clipRect =
            compact && preview != nil
            ? CGRect(
                x: map.x(part.bounds.lowerBound), y: rect.minY,
                width: max(1, map.x(part.bounds.upperBound) - map.x(part.bounds.lowerBound)), height: rect.height)
            : rect
        ink.clip(to: Path(clipRect))
        let focus = preview?.id ?? selected
        for e in events where e.id != focus {
            let box = box(e)
            if !box.intersects(rect) { continue }
            let opacity = 0.58 + 0.4 * SoundPhrase.effort(forPeakDB: e.db)
            let color = dim || part.levelWarning(at: e) != nil ? UI.dim.opacity(0.58) : tint.opacity(opacity)
            ink.fill(Path(roundedRect: box, cornerRadius: compact ? 1 : 3), with: .color(color))
            if !compact && part.duration(of: e) == nil {
                ink.fill(
                    Path(CGRect(x: box.minX, y: box.minY, width: 2, height: box.height)),
                    with: .color(UI.text.opacity(0.75)))
            }
            if !compact && box.height >= 12 && box.width > 42 {
                let text = Text(part.name(for: e.pitch)).font(.system(size: 10, weight: .semibold)).foregroundColor(
                    UI.bg)
                ink.draw(text, in: box.insetBy(dx: 4, dy: 0))
            }
        }
        if let e = preview ?? events.first(where: { $0.id == focus }) {
            var box = box(e)
            box.origin.y = max(rect.minY, min(rect.maxY - box.height, box.minY))
            let shape = Path(roundedRect: box, cornerRadius: 3)
            ink.fill(shape, with: .color(UI.text))
            ink.stroke(shape, with: .color(tint), lineWidth: 1.5)
            if !compact && box.width >= 11 {
                let trim = CGRect(x: box.maxX - 4, y: box.minY + 3, width: 1.5, height: max(2, box.height - 6))
                ink.fill(Path(trim), with: .color(UI.bg))
                if box.width >= 18, part.duration(of: e) != nil {
                    ink.fill(Path(trim.offsetBy(dx: 6 - box.width, dy: 0)), with: .color(UI.bg))
                }
            }
            if !compact && box.width >= 56 && box.height >= 12 {
                let text = Text(part.name(for: e.pitch)).font(.system(size: 10, weight: .bold)).foregroundColor(UI.bg)
                ink.draw(text, in: box.insetBy(dx: 7, dy: 0))
            }
        }
    }
}

extension SoundClipPlacement {
    func grid(in box: CGRect, map: TimeMap) -> PerformanceGrid? {
        guard let part = performance else { return nil }
        return PerformanceGrid(
            part,
            rect: CGRect(
                x: box.minX, y: box.minY + 9, width: box.width,
                height: max(6, box.height - 12)), map: map, compact: true)
    }
}
