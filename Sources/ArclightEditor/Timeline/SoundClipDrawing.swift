import ArclightCore
import SwiftUI

/// One stem clip in the timeline. All passes use the same clipped geometry.
struct SoundClipDrawing {
    let placement: SoundClipPlacement
    let box: CGRect
    let map: TimeMap
    let viewWidth: CGFloat
    let selected: Bool
    let hovered: Bool
    let activeHit: SoundClipHit?
    let showAutomation: Bool

    private var tint: Color { SoundStemStyle.tint(for: placement.role) }
    private var suppressed: Bool { placement.isAudiblySuppressed }
    private var interactive: Bool { (selected || hovered || activeHit != nil) && !placement.isMissingMedia }

    func draw(_ ctx: GraphicsContext, liveReadout: String?, preview: PhraseTimeline.Event?) {
        let grid = placement.grid(in: box, map: map)
        let detailed = interactive || placement.isMissingMedia || grid == nil
        let shape = Path(roundedRect: box, cornerRadius: 4)
        if detailed { background(ctx, shape: shape, regions: grid == nil) }
        if !placement.isMissingMedia, let peaks = placement.peaks, box.width > 4 {
            let wave = SoundEnvelopeDrawing.waveform(
                placement.clip, peaks: peaks, in: box, width: viewWidth, lane: grid == nil ? .stem : .performance,
                time: map.t)
            ctx.fill(wave, with: .color(suppressed ? UI.faint.opacity(0.45) : tint.opacity(0.55)))
        }
        grid?.draw(ctx, tint: tint, preview: preview, dim: suppressed)
        let clip = placement.clip
        if clip.audibleEnd > clip.audibleStart, !placement.isMissingMedia {
            let envelope = SoundClipGeometry.Envelope(clip, box: box, map: map)
            ramps(ctx, envelope: envelope, hasGrid: grid != nil)
            overlays(ctx, envelope: envelope)
            if interactive { grips(ctx, envelope: envelope) }
        }
        if detailed { ctx.stroke(shape, with: .color(border), lineWidth: selected ? 1.5 : 1) }
        label(ctx, liveReadout: liveReadout)
    }

    private var border: Color {
        if placement.isMissingMedia { return UI.warning }
        if selected { return UI.focus }
        return hovered ? tint.opacity(0.85) : UI.fieldBorder
    }

    private func background(_ ctx: GraphicsContext, shape: Path, regions: Bool) {
        // A consistent focus outline keeps selection distinct from the role color.
        let fill: Color =
            placement.isMissingMedia
            ? UI.warning.opacity(0.12)
            : selected
                ? UI.focus.opacity(0.20)
                : suppressed
                    ? UI.field.opacity(0.8)
                    : tint.opacity(hovered ? 0.17 : 0.11)
        ctx.fill(shape, with: .color(fill))
        if regions && !placement.isMissingMedia {
            for range in placement.soundRegions {
                let start = map.x(range.lowerBound)
                let end = map.x(range.upperBound)
                let highlight = CGRect(x: start, y: box.minY + 2, width: max(2, end - start), height: box.height - 4)
                ctx.fill(Path(roundedRect: highlight, cornerRadius: 2), with: .color(tint.opacity(0.14)))
            }
        }
        // Leading role bar inside clip.
        let barRect = CGRect(x: box.minX, y: box.minY, width: min(3, box.width), height: box.height)
        ctx.fill(
            Path(barRect),
            with: .color(placement.isMissingMedia ? UI.warning : tint.opacity(suppressed ? 0.35 : 0.9)))
    }

    private func ramps(_ ctx: GraphicsContext, envelope: SoundClipGeometry.Envelope, hasGrid: Bool) {
        let c = placement.clip
        let gy = SoundClipGeometry.gainY(c.gain, in: box)
        let xStart = envelope.start, xEnd = envelope.end
        let xFi = envelope.fadeIn, xFo = envelope.fadeOut
        func shade(edge: CGFloat, ramp: CGFloat) {
            var path = Path()
            path.move(to: CGPoint(x: edge, y: box.minY))
            path.addLine(to: CGPoint(x: ramp, y: box.minY))
            path.addLine(to: CGPoint(x: edge, y: box.maxY))
            path.closeSubpath()
            ctx.fill(path, with: .color(UI.bg.opacity(0.32)))
        }
        if c.fadeIn > 1e-4, xFi > xStart + 1 { shade(edge: xStart, ramp: xFi) }
        if c.fadeOut > 1e-4, xEnd > xFo + 1 { shade(edge: xEnd, ramp: xFo) }

        // Solid gain envelope line (clip gain + fade ramps).
        if interactive || (!hasGrid && (abs(c.gain - 1) > 0.01 || c.fadeIn > 0 || c.fadeOut > 0)) {
            var envLine = Path()
            envLine.move(to: CGPoint(x: xStart, y: c.fadeIn > 1e-4 ? box.maxY - 3 : gy))
            if c.fadeIn > 1e-4 { envLine.addLine(to: CGPoint(x: xFi, y: gy)) }
            envLine.addLine(to: CGPoint(x: xFo, y: gy))
            if c.fadeOut > 1e-4 {
                envLine.addLine(to: CGPoint(x: xEnd, y: box.maxY - 3))
            } else {
                envLine.addLine(to: CGPoint(x: xEnd, y: gy))
            }
            ctx.stroke(
                envLine,
                with: .color(activeHit == .gain ? UI.focus : UI.text.opacity(interactive ? 0.9 : 0.45)),
                lineWidth: activeHit == .gain ? 2 : 1.2)
        }
    }

    private func overlays(_ ctx: GraphicsContext, envelope: SoundClipGeometry.Envelope) {
        let c = placement.clip
        func curve(step: CGFloat, limit: Int, gain: (Double) -> Double) -> Path {
            let estimate = (envelope.end - envelope.start) / step
            let steps = Int(min(CGFloat(limit), max(2, estimate)))
            var path = Path()
            for i in 0...steps {
                let fraction = Double(i) / Double(steps)
                let t = c.audibleStart + (c.audibleEnd - c.audibleStart) * fraction
                let p = CGPoint(x: map.x(t), y: SoundClipGeometry.gainY(c.gain * gain(t), in: box))
                if i == 0 { path.move(to: p) } else { path.addLine(to: p) }
            }
            return path
        }
        if showAutomation || selected, let fx = ClipFX(placement.ref), !fx.automation.isEmpty {
            let path = curve(step: 6, limit: 64) { t in
                fx.automationGain(at: c.loopPosition(at: t)?.head ?? max(0, c.filePosition(at: t)))
            }
            ctx.stroke(path, with: .color(UI.accent.opacity(0.9)), style: StrokeStyle(lineWidth: 1.25, dash: [4, 3]))
        }
        if c.duck > 0, !c.speech.isEmpty {
            let path = curve(step: 5, limit: 80) { pow(10.0, -c.duck * c.ducked(at: $0) / 20.0) }
            ctx.stroke(
                path, with: .color(UI.stemTint(.voice).opacity(0.85)),
                style: StrokeStyle(lineWidth: 1.25, dash: [2, 2]))
        }
    }

    private func grips(_ ctx: GraphicsContext, envelope: SoundClipGeometry.Envelope) {
        if let handles = envelope.handles {
            SoundEnvelopeDrawing.fadeHandle(handles.leading, active: activeHit == .fadeIn, context: ctx)
            SoundEnvelopeDrawing.fadeHandle(handles.trailing, active: activeHit == .fadeOut, context: ctx)
        }
        if box.width >= SoundClipGeometry.trimWidth {
            for (gx, isActive) in [(box.minX + 2.5, activeHit == .trimIn), (box.maxX - 4.5, activeHit == .trimOut)] {
                ctx.fill(
                    Path(roundedRect: CGRect(x: gx, y: box.midY - 6, width: 2, height: 12), cornerRadius: 1),
                    with: .color(isActive ? UI.focus : UI.text.opacity(0.85)))
            }
        }
    }

    private func label(_ ctx: GraphicsContext, liveReadout: String?) {
        // During an edit replace the title with a readout sized to the actual text.
        if let readout = liveReadout, selected {
            let text = ctx.resolve(Text(readout).font(UI.monoSmall).foregroundColor(UI.text))
            let width = ceil(text.measure(in: CGSize(width: 240, height: 18)).width) + 14
            let pillX = min(max(box.minX + 6, 6), max(6, viewWidth - width - 6))
            let pillRect = CGRect(x: pillX, y: box.maxY - 21, width: width, height: 18)
            ctx.fill(Path(roundedRect: pillRect, cornerRadius: 4), with: .color(UI.panel.opacity(0.95)))
            ctx.stroke(Path(roundedRect: pillRect, cornerRadius: 4), with: .color(UI.focus), lineWidth: 1)
            ctx.draw(text, at: CGPoint(x: pillRect.midX, y: pillRect.midY))
        } else if placement.isMissingMedia {
            SoundEnvelopeDrawing.drawTitle(
                "Missing: \(placement.displayName)", color: UI.warning,
                in: box, viewWidth: viewWidth, context: ctx)
        }
    }
}
