import ArclightCore
import SwiftUI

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
                    Button {
                        onSelect(level)
                    } label: {
                        Text(level.label)
                            .font(.system(size: 11, weight: level == selected ? .semibold : .regular))
                            .foregroundStyle(level == selected || hovered == level ? UI.text : UI.label2)
                            .fixedSize()
                            .padding(.horizontal, 4)
                            .hitArea()
                    }
                    .buttonStyle(.plain)
                    .position(x: labelX(i, width: geo.size.width), y: geo.size.height / 2)
                    .cursor(.pointingHand)
                    .onHover { on in hovered = on ? level : (hovered == level ? nil : hovered) }
                }
            }
            .frame(height: 16)

            GeometryReader { geo in
                let i = index(of: selected)
                let x = knobX(i, width: geo.size.width)
                let fillWidth = max(knobWidth + 4, x + knobWidth / 2 + 2)
                ZStack(alignment: .leading) {
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(UI.field)
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(UI.ai.opacity(0.24))
                        .frame(width: fillWidth)
                        .animation(reduceMotion ? nil : .spring(duration: 0.24, bounce: 0.16), value: selected)
                    HStack(spacing: 0) {
                        ForEach(levels.indices, id: \.self) { idx in
                            Circle()
                                .fill(idx <= i ? UI.ai.opacity(0.65) : UI.faint.opacity(0.45))
                                .frame(width: 4, height: 4)
                                .frame(maxWidth: .infinity)
                        }
                    }
                    .padding(.horizontal, 8)
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .strokeBorder(UI.border, lineWidth: 1)
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(UI.accent)
                        .frame(width: knobWidth, height: geo.size.height - 4)
                        .offset(x: x - knobWidth / 2)
                        .animation(reduceMotion ? nil : .spring(duration: 0.24, bounce: 0.16), value: selected)
                }
                .contentShape(.rect)
                .cursor(.pointingHand)
                .gesture(
                    DragGesture(minimumDistance: 0).onChanged { value in
                        let level = nearestLevel(atX: value.location.x, width: geo.size.width)
                        if level != selected { onSelect(level) }
                    })
            }
            .frame(height: 24)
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
