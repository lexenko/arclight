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
                        .tabPill(
                            selected: on, padding: 7, height: 24, cornerRadius: 6, gap: 1,
                            hitHeight: 26, id: "selection", in: ns)
                }
                .buttonStyle(.plain).cursor(.pointingHand)
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
        .padding(2)
        .background(RoundedRectangle(cornerRadius: 8).fill(UI.panel))
        .overlay(RoundedRectangle(cornerRadius: 8).stroke(UI.border))
        .animation(Motion.animation(UI.snappy), value: selection)
    }
}
