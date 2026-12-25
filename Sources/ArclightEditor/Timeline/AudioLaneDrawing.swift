import AppKit
import ArclightCore
import SwiftUI

enum SoundClipHit: Equatable {
    case none
    case body
    case trimIn
    case trimOut
    case gain
    case fadeIn
    case fadeOut
}

enum SoundClipGeometry {
    static let verticalPad: CGFloat = 4

    static func box(for placement: SoundClipPlacement, in row: SoundStemRow, map: TimeMap) -> CGRect {
        let localSlot = max(0, placement.slot - row.visibleSlotRange.lowerBound)
        let perPage = max(1, row.visibleSlotRange.count)
        let slotH = (row.height - verticalPad * 2) / CGFloat(perPage)
        let y = row.yOffset + verticalPad + CGFloat(localSlot) * slotH
        let a = map.x(placement.clip.start)
        let b = map.x(placement.clip.end)
        return CGRect(x: a, y: y + 1, width: max(b - a, 4), height: max(18, slotH - 2))
    }

    static func gainY(_ gain: Double, in box: CGRect) -> CGFloat {
        let inset: CGFloat = 6
        let usable = max(6, box.height - inset * 2)
        let norm = SoundStemStyle.normalizedGain(gain)
        return box.maxY - inset - CGFloat(norm) * usable
    }

    static func gain(atY y: CGFloat, in box: CGRect) -> Double {
        let inset: CGFloat = 6
        let usable = max(6, box.height - inset * 2)
        let norm = Double((box.maxY - inset - y) / usable)
        return SoundStemStyle.linearGain(fromNormalized: norm)
    }

    /// Resolve hit target in strict priority order: fade handles → trim edges → gain line → body.
    static func hitTest(
        _ point: CGPoint,
        placement: SoundClipPlacement,
        box: CGRect,
        map: TimeMap,
        showHandles: Bool
    ) -> SoundClipHit {
        guard box.insetBy(dx: -5, dy: -2).contains(point) else { return .none }
        let c = placement.clip
        if showHandles && box.width >= 32 {
            let fiX = max(box.minX + 5, min(box.maxX - 10, map.x(c.audibleStart + c.fadeIn)))
            let foX = min(box.maxX - 5, max(box.minX + 10, map.x(c.fadeOutStart)))
            let topY = box.minY + 6
            if abs(point.y - topY) <= 8 {
                if abs(point.x - fiX) <= 8 { return .fadeIn }
                if abs(point.x - foX) <= 8 { return .fadeOut }
            }
        }
        if showHandles && box.width >= 24 {
            if abs(point.x - box.minX) <= 6 { return .trimIn }
            if abs(point.x - box.maxX) <= 6 { return .trimOut }
        }
        if showHandles && box.width >= 20 {
            let gy = gainY(c.gain, in: box)
            if abs(point.y - gy) <= 5, point.x >= box.minX + 4, point.x <= box.maxX - 4 {
                return .gain
            }
        }
        return box.contains(point) ? .body : .none
    }
}

struct SoundEnvelopeDrawing {
    static func drawStemClip(
        _ ctx: GraphicsContext,
        placement: SoundClipPlacement,
        box: CGRect,
        map: TimeMap,
        viewWidth: CGFloat,
        selected: Bool,
        hovered: Bool,
        activeHit: SoundClipHit?,
        showAutomation: Bool,
        liveReadout: String?
    ) {
        let c = placement.clip
        let tint = SoundStemStyle.tint(for: placement.role)
        let suppressed = placement.isAudiblySuppressed
        let shape = Path(roundedRect: box, cornerRadius: 4)

        // Subtle role-tinted fill; selection uses UI.accent.
        let fill: Color =
            placement.isMissingMedia
            ? UI.warning.opacity(0.12)
            : selected
                ? UI.accent.opacity(0.20)
                : suppressed
                    ? UI.field.opacity(0.8)
                    : tint.opacity(hovered ? 0.17 : 0.11)
        ctx.fill(shape, with: .color(fill))

        // Leading role bar inside clip.
        let barRect = CGRect(x: box.minX, y: box.minY, width: min(3, box.width), height: box.height)
        ctx.fill(
            Path(barRect), with: .color(placement.isMissingMedia ? UI.warning : tint.opacity(suppressed ? 0.35 : 0.9)))

        // Waveform drawing.
        if !placement.isMissingMedia, let peaks = placement.peaks, !peaks.isEmpty, c.fileDuration > 0, box.width > 4 {
            var wave = Path()
            let mid = box.midY
            let half = max(2, box.height / 2 - 4)
            let x0 = max(0, box.minX)
            let x1 = min(viewWidth, box.maxX)
            var x = floor(x0)
            let n = Double(peaks.count)
            while x < x1 {
                let ta = map.t(x)
                let tb = map.t(x + 1)
                let fa = c.filePosition(at: ta)
                let fb = c.filePosition(at: tb)
                let ia = max(0, Int(fa / c.fileDuration * n))
                let ib = min(peaks.count - 1, Int(fb / c.fileDuration * n))
                if ia <= ib, ia < peaks.count {
                    var pk: Float = 0
                    for i in ia...ib { pk = max(pk, peaks[i]) }
                    let env = c.envelope(at: (ta + tb) / 2)
                    let scaled = min(1.0, Double(pk) * min(env, 2.0))
                    let h = min(half, CGFloat(scaled) * half)
                    if h > 0.35 {
                        wave.addRect(CGRect(x: x, y: mid - h, width: 1, height: h * 2))
                    }
                }
                x += 1
            }
            ctx.fill(wave, with: .color(suppressed ? UI.faint.opacity(0.45) : tint.opacity(0.55)))
        }

        // Fade-in & fade-out visual ramps.
        let a = c.audibleStart
        let e = c.audibleEnd
        let showInteractive = (selected || hovered || activeHit != nil) && !placement.isMissingMedia
        if e > a, !placement.isMissingMedia {
            let gy = SoundClipGeometry.gainY(c.gain, in: box)
            let xStart = max(box.minX, map.x(a))
            let xEnd = min(box.maxX, map.x(e))
            let xFi = min(xEnd, max(xStart, map.x(a + c.fadeIn)))
            let xFo = max(xStart, min(xEnd, map.x(c.fadeOutStart)))

            if c.fadeIn > 1e-4, xFi > xStart + 1 {
                var shade = Path()
                shade.move(to: CGPoint(x: xStart, y: box.minY))
                shade.addLine(to: CGPoint(x: xFi, y: box.minY))
                shade.addLine(to: CGPoint(x: xStart, y: box.maxY))
                shade.closeSubpath()
                ctx.fill(shade, with: .color(UI.bg.opacity(0.32)))
            }
            if c.fadeOut > 1e-4, xEnd > xFo + 1 {
                var shade = Path()
                shade.move(to: CGPoint(x: xFo, y: box.minY))
                shade.addLine(to: CGPoint(x: xEnd, y: box.minY))
                shade.addLine(to: CGPoint(x: xEnd, y: box.maxY))
                shade.closeSubpath()
                ctx.fill(shade, with: .color(UI.bg.opacity(0.32)))
            }

            // Solid gain envelope line (clip gain + fade ramps).
            if showInteractive || abs(c.gain - 1) > 0.01 || c.fadeIn > 0 || c.fadeOut > 0 {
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
                    with: .color(activeHit == .gain ? UI.accent : UI.text.opacity(showInteractive ? 0.9 : 0.45)),
                    lineWidth: activeHit == .gain ? 2 : 1.2)
            }

            // Dashed automation overlay (evaluated on processed-file clock via ClipFX.automationGain).
            if let fx = ClipFX(placement.ref), !fx.automation.isEmpty, showAutomation || selected {
                var autoPath = Path()
                let steps = max(2, min(64, Int((xEnd - xStart) / 6)))
                for i in 0...steps {
                    let frac = Double(i) / Double(steps)
                    let t = a + (e - a) * frac
                    let fileT = max(0, c.filePosition(at: t))
                    let autoGain = c.gain * fx.automationGain(at: fileT)
                    let p = CGPoint(x: map.x(t), y: SoundClipGeometry.gainY(autoGain, in: box))
                    if i == 0 { autoPath.move(to: p) } else { autoPath.addLine(to: p) }
                }
                ctx.stroke(
                    autoPath,
                    with: .color(UI.accent.opacity(0.9)),
                    style: StrokeStyle(lineWidth: 1.25, dash: [4, 3]))
            }

            // Dotted "Ducked by voice" overlay using AudioClip.ducked(at:).
            if c.duck > 0, !c.speech.isEmpty {
                var duckPath = Path()
                let steps = max(2, min(80, Int((xEnd - xStart) / 5)))
                for i in 0...steps {
                    let frac = Double(i) / Double(steps)
                    let t = a + (e - a) * frac
                    let duckMul = pow(10.0, -c.duck * c.ducked(at: t) / 20.0)
                    let p = CGPoint(x: map.x(t), y: SoundClipGeometry.gainY(c.gain * duckMul, in: box))
                    if i == 0 { duckPath.move(to: p) } else { duckPath.addLine(to: p) }
                }
                ctx.stroke(
                    duckPath,
                    with: .color(UI.stemTint(.voice).opacity(0.85)),
                    style: StrokeStyle(lineWidth: 1.25, dash: [2, 2]))
            }

            // Top-corner fade handles when selected or hovered and clip is wide enough.
            if showInteractive && box.width >= 32 {
                let topY = box.minY + 6
                let fiHandleX = max(box.minX + 5, min(box.maxX - 10, xFi))
                let foHandleX = min(box.maxX - 5, max(box.minX + 10, xFo))
                for (hx, isActive) in [(fiHandleX, activeHit == .fadeIn), (foHandleX, activeHit == .fadeOut)] {
                    let r = CGRect(x: hx - 3.5, y: topY - 3.5, width: 7, height: 7)
                    ctx.fill(Path(ellipseIn: r), with: .color(isActive ? UI.accent : UI.text))
                    ctx.stroke(Path(ellipseIn: r), with: .color(UI.panel), lineWidth: 1)
                }
            }

            // Mid-edge trim grips.
            if showInteractive && box.width >= 24 {
                for (gx, isActive) in [(box.minX + 2.5, activeHit == .trimIn), (box.maxX - 4.5, activeHit == .trimOut)]
                {
                    ctx.fill(
                        Path(roundedRect: CGRect(x: gx, y: box.midY - 6, width: 2, height: 12), cornerRadius: 1),
                        with: .color(isActive ? UI.accent : UI.text.opacity(0.85)))
                }
            }
        }

        // Border stroke.
        let borderColor: Color =
            placement.isMissingMedia
            ? UI.warning
            : selected
                ? UI.accent
                : hovered ? tint.opacity(0.85) : UI.fieldBorder
        ctx.stroke(shape, with: .color(borderColor), lineWidth: selected ? 1.5 : 1)

        // Title & status chip.
        if box.width > 26 {
            var clipped = ctx
            clipped.clip(to: Path(box.insetBy(dx: 5, dy: 2)))
            let title = placement.isMissingMedia ? "Missing: \(placement.displayName)" : placement.displayName
            clipped.draw(
                Text(title).font(.system(size: 9.5, weight: .medium))
                    .foregroundColor(placement.isMissingMedia ? UI.warning : (suppressed ? UI.dim : UI.text)),
                at: CGPoint(x: max(box.minX, 0) + 6, y: box.minY + 8), anchor: .leading)
        }

        // Live dB / fade / trim readout pill during drag.
        if let readout = liveReadout, selected {
            let pillX = min(max(box.minX + 8, 8), max(8, viewWidth - 88))
            let pillY = max(box.minY + 20, box.midY)
            let pillRect = CGRect(x: pillX, y: pillY - 9, width: 68, height: 18)
            ctx.fill(Path(roundedRect: pillRect, cornerRadius: 4), with: .color(UI.panel.opacity(0.95)))
            ctx.stroke(Path(roundedRect: pillRect, cornerRadius: 4), with: .color(UI.accent), lineWidth: 1)
            ctx.draw(
                Text(readout).font(UI.monoSmall).foregroundColor(UI.text),
                at: CGPoint(x: pillRect.midX, y: pillRect.midY))
        }
    }
}

struct AudioLaneDrawing {
    let clip: AudioClip
    let ref: AudioRef
    let peaks: [Float]?
    let map: TimeMap
    var gainLabel = false
    var picked = false

    func draw(_ ctx: GraphicsContext, _ size: CGSize) {
        let c = clip
        let box = AudioLane.box(c, map, height: size.height)
        let muted = ref.mute == true
        ctx.fill(
            Path(roundedRect: box, cornerRadius: 3),
            with: .color(picked ? UI.accent.opacity(0.28) : (muted ? UI.field : UI.raised)))
        if picked {
            ctx.stroke(Path(roundedRect: box, cornerRadius: 3), with: .color(UI.accent), lineWidth: 1.5)
        }
        if let peaks, !peaks.isEmpty, c.fileDuration > 0 {
            var wave = Path()
            let mid = box.midY, half = box.height / 2 - 1
            let x0 = max(0, box.minX), x1 = min(size.width, box.maxX)
            var x = floor(x0)
            let n = Double(peaks.count)
            while x < x1 {
                let ta = map.t(x), tb = map.t(x + 1)
                let fa = c.filePosition(at: ta), fb = c.filePosition(at: tb)
                let ia = max(0, Int(fa / c.fileDuration * n)), ib = min(peaks.count - 1, Int(fb / c.fileDuration * n))
                if ia <= ib, ia < peaks.count {
                    var pk: Float = 0
                    for i in ia...ib { pk = max(pk, peaks[i]) }
                    let env = ta >= c.sceneDuration ? c.gain : c.envelope(at: (ta + tb) / 2)
                    let h = min(half, CGFloat(Double(pk) * min(env, 2)) * half)
                    if h > 0.25 { wave.addRect(CGRect(x: x, y: mid - h, width: 1, height: h * 2)) }
                }
                x += 1
            }
            ctx.fill(wave, with: .color(muted ? UI.faint : UI.dim))
        }
        ctx.stroke(Path(roundedRect: box, cornerRadius: 3), with: .color(UI.fieldBorder), lineWidth: 1)
        ctx.draw(
            Text((ref.src as NSString).lastPathComponent).font(.system(size: 9.5, weight: .medium)).foregroundColor(
                UI.label2),
            at: CGPoint(x: max(box.minX, 0) + 5, y: box.minY + 7), anchor: .leading)
        let a = c.audibleStart, e = c.audibleEnd
        guard e > a else { return }
        var ts = [a, a + c.fadeIn, c.fadeOutStart, e].filter { $0 >= a && $0 <= e }
        ts.sort()
        var line = Path()
        for (i, t) in ts.enumerated() {
            let g = c.envelope(at: t >= e ? e - 1e-6 : t)
            let p = CGPoint(x: map.x(t), y: AudioLane.gainY(g, height: size.height))
            if i == 0 { line.move(to: p) } else { line.addLine(to: p) }
        }
        ctx.stroke(line, with: .color(UI.text.opacity(0.85)), lineWidth: 1.2)
        let gy = AudioLane.gainY(c.gain, height: size.height)
        for x in [map.x(a + c.fadeIn), map.x(c.fadeOutStart)] {
            let r = CGRect(x: x - 3.5, y: gy - 3.5, width: 7, height: 7)
            ctx.fill(Path(ellipseIn: r), with: .color(UI.text))
            ctx.stroke(Path(ellipseIn: r), with: .color(UI.panel), lineWidth: 1)
        }
        if gainLabel {
            ctx.draw(
                Text(AudioClip.dB(c.gain)).font(UI.monoSmall).foregroundColor(UI.text),
                at: CGPoint(x: max(box.minX, 0) + 5, y: max(gy - 8, box.minY + 18)), anchor: .leading)
        }
    }
}
