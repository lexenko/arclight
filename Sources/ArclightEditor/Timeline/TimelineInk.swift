import SwiftUI

enum TimelineInk {
    static var playhead: Color { UI.accent }
    static var endLine: Color { UI.label2 }
    static var rowLine: Color { UI.border.opacity(0.6) }
    static var bar: Color { UI.fieldBorder }
    static var barSelected: Color { UI.focus.opacity(0.28) }
    static var barHidden: Color { UI.border }
    static var barStroke: Color { UI.faint.opacity(0.42) }
    static var key: Color { UI.label2 }
    static var propKey: Color { UI.text }
    static var selectedKey: Color { UI.focus }
    static var keyOutline: Color { UI.panel }
    static var boxFill: Color { UI.focus.opacity(0.10) }
    static var boxStroke: Color { UI.focus }

    static func lineRect(_ x: CGFloat, y: CGFloat = 0, width: CGFloat, height: CGFloat) -> CGRect {
        CGRect(x: x - width / 2, y: y, width: width, height: height)
    }

    static func drawPastEnd(_ ctx: GraphicsContext, _ size: CGSize, endX ex: CGFloat) {
        guard ex < size.width else { return }
        let x0 = max(ex, 0)
        let r = CGRect(x: x0, y: 0, width: size.width - x0, height: size.height)
        ctx.fill(Path(r), with: .color(UI.bg.opacity(UI.isDark ? 0.55 : 0.75)))
        var hatch = Path()
        let step: CGFloat = 9
        var x = ex + ((x0 - ex) / step).rounded(.down) * step - size.height
        while x < size.width {
            hatch.move(to: CGPoint(x: x, y: size.height)); hatch.addLine(to: CGPoint(x: x + size.height, y: 0))
            x += step
        }
        var c = ctx
        c.clip(to: Path(r))
        c.stroke(hatch, with: .color(UI.fieldBorder.opacity(UI.isDark ? 0.42 : 0.65)), lineWidth: 1)
    }

    static func drawEndLine(_ ctx: GraphicsContext, _ size: CGSize, endX ex: CGFloat) {
        ctx.fill(Path(lineRect(ex, width: 1, height: size.height)), with: .color(endLine))
    }

    struct Playhead: View {
        let clock: PlayClock
        let map: TimeMap
        var head = false

        var body: some View {
            Canvas { ctx, size in
                let px = map.x(clock.time)
                let start = head ? TL.markerBandH : 0
                ctx.fill(
                    Path(TimelineInk.lineRect(px, y: start, width: 3, height: size.height)),
                    with: .color(UI.bg.opacity(0.5)))
                ctx.fill(
                    Path(TimelineInk.lineRect(px, y: start, width: 1.5, height: size.height)),
                    with: .color(TimelineInk.playhead))
                guard head else { return }
                var h = Path()
                h.move(to: CGPoint(x: px - 5, y: start))
                h.addLine(to: CGPoint(x: px + 5, y: start))
                h.addLine(to: CGPoint(x: px + 5, y: start + 5))
                h.addLine(to: CGPoint(x: px, y: start + 10))
                h.addLine(to: CGPoint(x: px - 5, y: start + 5))
                h.closeSubpath()
                ctx.stroke(h, with: .color(UI.bg.opacity(0.65)), lineWidth: 2)
                ctx.fill(h, with: .color(TimelineInk.playhead))
            }
            .allowsHitTesting(false)
        }
    }

}
