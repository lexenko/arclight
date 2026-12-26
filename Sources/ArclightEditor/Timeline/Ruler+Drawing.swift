import ArclightCore
import SwiftUI

extension Ruler {
    func drawRuler(_ ctx: GraphicsContext, _ size: CGSize, _ map: TimeMap, _ range: SoundTimelineRange?) {
        let ex = map.x(doc.scene.duration)
        TimelineInk.drawPastEnd(ctx, size, endX: ex)
        ctx.fill(Path(CGRect(x: 0, y: TL.markerBandH, width: size.width, height: 1)), with: .color(UI.border))
        let tab = endTabX(ex, width: size.width, map: map, range: range)
        let steps = [1 / doc.fps, 2 / doc.fps, 5 / doc.fps, 0.25, 0.5, 1, 2, 5, 10, 15, 30, 60, 120, 300, 600]
        let major = steps.first { CGFloat($0) * map.pps >= 53 } ?? 600
        let minor = major < 0.25 ? 1 / doc.fps : major / 5
        var t = (doc.tlOffset / minor).rounded(.down) * minor
        let end = doc.tlOffset + doc.tlVisible
        var guardCount = 0
        while t <= end + 1e-6 && guardCount < 2000 {
            guardCount += 1
            let x = map.x(t)
            let isMajor = abs((t / major).rounded() * major - t) < 1e-6
            if isMajor {
                ctx.fill(Path(TimelineInk.lineRect(x, y: size.height - 8, width: 1, height: 8)), with: .color(UI.dim))
                let label =
                    major < 0.25
                    ? "f\(Int((t * doc.fps).rounded()))" : String(format: "%gs", (t * 100).rounded() / 100)
                let text = ctx.resolve(Text(label).font(UI.monoSmall).foregroundColor(UI.label2))
                let right = x + 5 + text.measure(in: CGSize(width: 160, height: 20)).width
                let hitsHandle =
                    range.map {
                        (x - 5...right + 10).contains(map.x($0.startSeconds))
                            || (x - 13...right + 2).contains(map.x($0.endSeconds))
                    } ?? false
                if !hitsHandle && right < size.width && (x > tab + 30 || right < tab - 3) {
                    ctx.draw(text, at: CGPoint(x: x + 5, y: TL.markerBandH + 10), anchor: .leading)
                }
            } else {
                ctx.fill(
                    Path(TimelineInk.lineRect(x, y: size.height - 4, width: 1, height: 4)),
                    with: .color(UI.faint.opacity(0.52)))
            }
            t += minor
        }
    }

    func drawWorkArea(_ ctx: GraphicsContext, _ size: CGSize, _ map: TimeMap, _ w: ClosedRange<Double>) {
        let a = map.x(w.lowerBound), b = map.x(w.upperBound)
        let band = CGRect(x: a, y: TL.markerBandH + 1, width: max(b - a, 1), height: size.height - TL.markerBandH - 1)
        ctx.fill(Path(band), with: .color(UI.text.opacity(doc.loopEnabled ? 0.08 : 0.04)))
        let bar = CGRect(x: a, y: size.height - 3, width: max(b - a, 1), height: 3)
        ctx.fill(Path(bar), with: .color(UI.text.opacity(doc.loopEnabled ? 0.7 : 0.35)))
        for x in [a, b] {
            ctx.fill(
                Path(TimelineInk.lineRect(x, y: TL.markerBandH + 1, width: 1, height: size.height)),
                with: .color(UI.text.opacity(0.5)))
        }
    }

    func drawPassage(
        _ ctx: GraphicsContext, _ size: CGSize, _ map: TimeMap, _ r: SoundTimelineRange, drafting: Bool
    ) {
        let a = map.x(r.startSeconds), b = map.x(r.endSeconds)
        let y = TL.markerBandH + 1
        let band = CGRect(x: a, y: y, width: max(b - a, 1), height: size.height - y)
        ctx.fill(Path(band), with: .color(UI.focus.opacity(0.17)))
        ctx.fill(Path(CGRect(x: a, y: y, width: band.width, height: 2)), with: .color(UI.focus))
        guard doc.moment.pinnedPassage == nil else { return }
        // Outward grips keep one-frame passages editable at fit zoom.
        for (x, start) in [(a, true), (b, false)] {
            let color = !drafting && hoverRangeStart == start ? UI.text : UI.focus
            let grip = CGRect(x: start ? x - 8 : x, y: y, width: 8, height: band.height)
            ctx.fill(Path(roundedRect: grip, cornerRadius: 2.5), with: .color(color))
            ctx.fill(Path(TimelineInk.lineRect(x, y: y, width: 1, height: band.height)), with: .color(color))
            ctx.fill(
                Path(TimelineInk.lineRect(grip.midX, y: grip.midY - 4, width: 1.5, height: 8)),
                with: .color(UI.bg.opacity(0.85)))
        }
    }

    func drawReadout(_ ctx: GraphicsContext, _ size: CGSize, _ map: TimeMap, _ r: SoundTimelineRange) -> CGRect {
        let label = "\(TransportBar.timecode(r.startSeconds)) – \(TransportBar.timecode(r.endSeconds))"
        let text = ctx.resolve(Text(label).font(UI.monoSmall.weight(.medium)).foregroundColor(UI.bg))
        let w = text.measure(in: CGSize(width: 240, height: 20)).width + 14
        let center = map.x((r.startSeconds + r.endSeconds) / 2)
        let x = min(max(0, center - w / 2), max(0, size.width - w))
        let bubble = CGRect(x: x, y: 0, width: w, height: TL.markerBandH)
        ctx.fill(Path(roundedRect: bubble, cornerRadius: 4), with: .color(UI.focus))
        ctx.draw(text, at: CGPoint(x: bubble.midX, y: bubble.midY))
        return bubble.insetBy(dx: -3, dy: 0)
    }

    func endTabX(_ ex: CGFloat, width: CGFloat, map: TimeMap, range: SoundTimelineRange?) -> CGFloat {
        guard ex >= 0, ex <= width else { return ex }
        let afterGrip = range.map { map.x($0.endSeconds) + 10 } ?? ex
        let x = max(ex, afterGrip)
        return x + 30 > width ? ex - 32 : x
    }

    func drawEnd(_ ctx: GraphicsContext, _ size: CGSize, _ map: TimeMap, _ d: Double, _ range: SoundTimelineRange?) {
        let ex = map.x(d)
        guard ex >= 0, ex <= size.width else { return }
        let active = drag == .end || hoverEnd
        let color = active ? UI.text : UI.dim
        let start = TL.markerBandH + 1
        ctx.fill(Path(TimelineInk.lineRect(ex, y: start, width: 1, height: size.height - start)), with: .color(color))
        let label = active ? "END \(fmt((d * 100).rounded() / 100))s" : "END"
        let text = ctx.resolve(Text(label).font(Self.endFont).foregroundColor(color))
        let w = active ? text.measure(in: CGSize(width: 200, height: 20)).width + 10 : 30
        let x = endTabX(ex, width: size.width, map: map, range: range)
        let tab = CGRect(x: min(x, size.width - w), y: start + 2, width: w, height: 16)
        ctx.fill(Path(roundedRect: tab, cornerRadius: 3), with: .color(UI.raised))
        ctx.draw(text, at: CGPoint(x: tab.midX, y: tab.midY))
    }

    func drawMarkers(_ ctx: GraphicsContext, _ flags: [MarkerStyle.Flag], avoiding readout: CGRect?) {
        for flag in flags {
            if let readout, readout.intersects(flag.rect) { continue }
            let m = flag.marker, x = flag.rect.minX
            let c = MarkerStyle.color(m)
            let active = hoverMarker == m.name || renaming == m.name || draggingMarker(m.name)
            ctx.fill(Path(roundedRect: flag.rect, cornerRadius: 3), with: .color(c.opacity(active ? 1 : 0.15)))
            ctx.fill(Path(CGRect(x: x, y: 1, width: 2, height: TL.markerBandH - 1)), with: .color(c))
            if let label = flag.label {
                ctx.draw(
                    Text(label).font(MarkerStyle.font).foregroundColor(active ? MarkerStyle.textColor(m) : UI.text),
                    at: CGPoint(x: x + 6, y: TL.markerBandH / 2), anchor: .leading)
            }
        }
    }

    private func draggingMarker(_ name: String) -> Bool {
        if case .marker(let id, _) = drag { return name == id }
        return false
    }
}
