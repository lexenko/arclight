import SwiftUI

extension View {
    func tabPill(
        selected: Bool, padding: CGFloat, height: CGFloat, cornerRadius: CGFloat, gap: CGFloat, hitHeight: CGFloat?,
        id: String, in namespace: Namespace.ID
    ) -> some View {
        modifier(
            TabPill(
                selected: selected, padding: padding, height: height, cornerRadius: cornerRadius, gap: gap,
                hitHeight: hitHeight, id: id, namespace: namespace))
    }
}

private struct TabPill: ViewModifier {
    let selected: Bool
    let padding, height, cornerRadius, gap: CGFloat
    let hitHeight: CGFloat?
    let id: String
    let namespace: Namespace.ID

    @ViewBuilder
    func body(content: Content) -> some View {
        let pill =
            content
            .foregroundStyle(selected ? UI.text : UI.dim)
            .padding(.horizontal, padding).frame(height: height)
            .background {
                if selected {
                    RoundedRectangle(cornerRadius: cornerRadius).fill(UI.selected).matchedGeometryEffect(
                        id: id, in: namespace)
                }
            }
            .padding(.horizontal, gap)
        if let hitHeight {
            pill.frame(height: hitHeight).hitArea()
        } else {
            pill.frame(maxHeight: .infinity).hitArea()
        }
    }
}

/// Text-only tabs use the same sliding selection as the workspace and Settings.
struct AnimatedTabs<Value: Hashable>: View {
    let options: [Value]
    @Binding var selection: Value
    var fill = false
    let title: (Value) -> String
    @Environment(\.layoutDirection) private var direction
    @Namespace private var ns

    var body: some View {
        let layout = fill ? AnyLayout(HStackLayout(spacing: 0)) : AnyLayout(FlowLayout(spacing: 0))
        layout {
            ForEach(options, id: \.self) { option in
                let on = selection == option
                Button {
                    if !on { selection = option }
                } label: {
                    Text(title(option)).font(.system(size: 12, weight: on ? .semibold : .regular))
                        .lineLimit(1).minimumScaleFactor(0.85)
                        .frame(maxWidth: fill ? .infinity : nil)
                        .padding(.horizontal, fill ? 0 : 8)
                        .frame(height: 26)
                        .foregroundStyle(on ? UI.text : UI.dim)
                        .background {
                            if !fill && on {
                                RoundedRectangle(cornerRadius: 6).fill(UI.selected)
                                    .matchedGeometryEffect(id: "selection", in: ns).padding(1)
                            }
                        }.contentShape(Rectangle())
                }
                .buttonStyle(.plain).cursor(.pointingHand)
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
        .background {
            // One persistent indicator. Moving a background between separate native buttons
            // can tear it down before the next button receives the selection.
            if fill, let index = options.firstIndex(of: selection) {
                GeometryReader { proxy in
                    let width = proxy.size.width / CGFloat(options.count)
                    let slot = direction == .rightToLeft ? options.count - 1 - index : index
                    RoundedRectangle(cornerRadius: 6).fill(UI.selected).padding(1)
                        .frame(width: width, height: proxy.size.height)
                        .position(x: (CGFloat(slot) + 0.5) * width, y: proxy.size.height / 2)
                }.allowsHitTesting(false)
            }
        }
        .padding(2)
        .background(RoundedRectangle(cornerRadius: 8).fill(UI.panel))
        .overlay(RoundedRectangle(cornerRadius: 8).stroke(UI.border))
        .animation(Motion.animation(UI.snappy), value: selection)
    }
}
