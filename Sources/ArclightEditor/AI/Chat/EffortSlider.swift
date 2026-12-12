import ArclightCore
import SwiftUI

/// The thinking-effort slider (inspired by Thauma's EffortPicker): level labels over a dark track of twinkling
/// violet-to-lilac dots that glow denser toward a draggable white knob with a spring animation.
struct EffortSlider: View {
    let levels: [ChatEffort]
    let selected: ChatEffort
    let onSelect: (ChatEffort) -> Void

    private let knobWidth: CGFloat = 28

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var hovered: ChatEffort?

    init(
        levels: [ChatEffort] = ChatEffort.allCases, selected: ChatEffort,
        onSelect: @escaping (ChatEffort) -> Void
    ) {
        self.levels = levels
        self.selected = selected
        self.onSelect = onSelect
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            GeometryReader { geo in
                ForEach(Array(levels.enumerated()), id: \.offset) { i, level in
                    Text(level.label)
                        .font(.system(size: 11, weight: level == selected ? .semibold : .regular))
                        .foregroundStyle(level == selected || hovered == level ? UI.text : UI.label2)
                        .fixedSize()
                        .position(x: labelX(i, width: geo.size.width), y: geo.size.height / 2)
                        .contentShape(.rect.inset(by: -6))
                        .cursor(.pointingHand)
                        .onHover { on in hovered = on ? level : (hovered == level ? nil : hovered) }
                        .onTapGesture { onSelect(level) }
                }
            }
            .frame(height: 14)

            GeometryReader { geo in
                let x = knobX(index(of: selected), width: geo.size.width)
                ZStack(alignment: .leading) {
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .fill(Color.black.opacity(0.6))
                    SwiftUI.TimelineView(.animation(minimumInterval: 1.0 / 30.0, paused: reduceMotion)) { timeline in
                        EffortDotField(
                            knobCenter: x,
                            time: reduceMotion ? 0 : timeline.date.timeIntervalSinceReferenceDate)
                    }
                    .drawingGroup()
                    .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .strokeBorder(UI.border, lineWidth: 0.5)
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .fill(.white)
                        .shadow(color: .black.opacity(0.35), radius: 3, y: 1)
                        .frame(width: knobWidth, height: geo.size.height - 4)
                        .offset(x: x - knobWidth / 2)
                        .animation(reduceMotion ? nil : .spring(duration: 0.32, bounce: 0.22), value: selected)
                }
                .contentShape(.rect)
                .cursor(.pointingHand)
                .gesture(
                    DragGesture(minimumDistance: 0).onChanged { value in
                        let level = nearestLevel(atX: value.location.x, width: geo.size.width)
                        if level != selected { onSelect(level) }
                    })
            }
            .frame(height: 28)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Thinking effort")
        .accessibilityValue(selected.label)
        .accessibilityAdjustableAction { direction in
            let i = index(of: selected)
            switch direction {
            case .increment: if i + 1 < levels.count { onSelect(levels[i + 1]) }
            case .decrement: if i > 0 { onSelect(levels[i - 1]) }
            @unknown default: break
            }
        }
    }

    private func index(of level: ChatEffort) -> Int { levels.firstIndex(of: level) ?? 0 }

    /// Knob centers spread evenly; the ends sit flush with the track.
    private func knobX(_ i: Int, width: CGFloat) -> CGFloat {
        guard levels.count > 1 else { return width - knobWidth / 2 - 2 }
        let usable = max(0, width - knobWidth - 4)
        return 2 + knobWidth / 2 + usable * CGFloat(i) / CGFloat(levels.count - 1)
    }

    private func labelX(_ i: Int, width: CGFloat) -> CGFloat {
        let x = knobX(i, width: width)
        if i == 0 { return max(x, 14) }
        if i == levels.count - 1 { return min(x, width - 14) }
        return x
    }

    private func nearestLevel(atX x: CGFloat, width: CGFloat) -> ChatEffort {
        levels.indices.min { abs(knobX($0, width: width) - x) < abs(knobX($1, width: width) - x) }
            .map { levels[$0] } ?? selected
    }
}

/// A grid of small dots: sparse and dim at the left, denser and brighter toward the knob, each
/// twinkling on its own phase. Right of the knob only a faint grid remains.
private struct EffortDotField: View {
    let knobCenter: CGFloat
    let time: TimeInterval

    var body: some View {
        Canvas { context, size in
            let step: CGFloat = 4.5, dot: CGFloat = 2.4
            let cols = Int(size.width / step), rows = Int(size.height / step)
            let edge = max(knobCenter - 14, 1)
            for c in 0..<cols {
                let x = CGFloat(c) * step + 2
                for r in 0..<rows {
                    let y = CGFloat(r) * step + 2.5
                    let seed = Double(((c &* 73_856_093) ^ (r &* 19_349_663)) & 0xFFFF) / 65_535
                    let rect = CGRect(x: x, y: y, width: dot, height: dot)
                    if x < edge {
                        let t = Double(x / edge)
                        let density = pow(t, 1.6)
                        guard seed < density * 0.95 + 0.04 else { continue }
                        let twinkle = 0.55 + 0.45 * sin(time * (1.4 + seed * 2.2) + seed * 40)
                        let alpha = (0.18 + 0.82 * density) * twinkle
                        // Violet at the far end, warming to lilac-white close to the knob.
                        let color = Color(red: 0.62 + 0.38 * t, green: 0.45 + 0.5 * t * t, blue: 1.0)
                        context.fill(Path(rect), with: .color(color.opacity(alpha)))
                    } else {
                        context.fill(Path(rect), with: .color(.white.opacity(0.05)))
                    }
                }
            }
        }
    }
}
