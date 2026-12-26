import ArclightCore
import SwiftUI

enum SoundEnvelopeDrawing {
    /// Keep the title off the fade handles. The plate stays inside the visible
    /// part of the clip, even when the waveform is zoomed past its start.
    static func drawTitle(
        _ title: String, color: Color, in box: CGRect, viewWidth: CGFloat, context: GraphicsContext
    ) {
        let x = max(0, box.minX) + 6
        let room = min(box.maxX, viewWidth) - x - 6
        guard room >= 24, box.height >= 21 else { return }
        let text = context.resolve(Text(title).font(.system(size: 11, weight: .medium)).foregroundColor(color))
        let width = min(room, ceil(text.measure(in: CGSize(width: room, height: 14)).width) + 8)
        let rect = CGRect(x: x, y: box.maxY - 19, width: width, height: 16)
        context.fill(Path(roundedRect: rect, cornerRadius: 3), with: .color(UI.panel.opacity(0.88)))
        context.draw(text, in: rect.insetBy(dx: 4, dy: 1))
    }

    enum Lane { case reference, motion, stem, performance }

    /// A column spans the same source interval for all lanes. The compact
    /// motion lane has its own local map and the reference continues past the cut.
    static func waveform(
        _ clip: AudioClip, peaks: [Float], in box: CGRect, width: CGFloat,
        lane: Lane, time: (CGFloat) -> Double
    ) -> Path {
        var path = Path()
        guard !peaks.isEmpty, clip.fileDuration > 0 else { return path }
        let mid = lane == .performance ? box.minY + 5 : box.midY
        let half: CGFloat
        let threshold: CGFloat
        switch lane {
        case .reference, .motion:
            half = box.height / 2 - 1
            threshold = 0.25
        case .stem, .performance:
            half = lane == .stem ? max(2, box.height / 2 - 4) : 4
            threshold = 0.35
        }
        let end = min(width, box.maxX)
        var x = floor(max(0, box.minX))
        while x < end {
            let a = time(x), b = time(x + 1)
            let peak = clip.waveformPeak(peaks, from: a, to: b)
            if peak > 0 {
                let envelope: Double
                switch lane {
                case .reference where a >= clip.sceneDuration: envelope = clip.gain
                case .motion: envelope = clip.envelope(at: time(x + 0.5))
                default: envelope = clip.envelope(at: (a + b) / 2)
                }
                let height = min(half, CGFloat(Double(peak) * min(envelope, 2)) * half)
                if height > threshold {
                    path.addRect(CGRect(x: x, y: mid - height, width: 1, height: height * 2))
                }
            }
            x += 1
        }
        return path
    }

    static func fadeHandle(_ point: CGPoint, active: Bool, context: GraphicsContext) {
        let rect = CGRect(x: point.x - 3.5, y: point.y - 3.5, width: 7, height: 7)
        let shape = Path(ellipseIn: rect)
        context.fill(shape, with: .color(active ? UI.focus : UI.text))
        context.stroke(shape, with: .color(UI.panel), lineWidth: 1)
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
            with: .color(picked ? UI.focus.opacity(0.20) : (muted ? UI.field : UI.raised)))
        if let peaks {
            let wave = SoundEnvelopeDrawing.waveform(
                c, peaks: peaks, in: box, width: size.width, lane: .reference, time: map.t)
            ctx.fill(wave, with: .color(muted ? UI.faint : UI.dim))
        }
        ctx.stroke(
            Path(roundedRect: box, cornerRadius: 3),
            with: .color(picked ? UI.focus : UI.fieldBorder), lineWidth: picked ? 1.5 : 1)
        if !gainLabel {
            SoundEnvelopeDrawing.drawTitle(
                (ref.src as NSString).lastPathComponent, color: muted ? UI.label2 : UI.text,
                in: box, viewWidth: size.width, context: ctx)
        }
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
            SoundEnvelopeDrawing.fadeHandle(CGPoint(x: x, y: gy), active: false, context: ctx)
        }
        if gainLabel {
            ctx.draw(
                Text(AudioClip.dB(c.gain)).font(UI.monoSmall).foregroundColor(UI.text),
                at: CGPoint(x: max(box.minX, 0) + 5, y: max(gy - 8, box.minY + 18)), anchor: .leading)
        }
    }
}
