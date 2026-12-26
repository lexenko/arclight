import SwiftUI

/// Only replace the page inside a stable slot. An animation on the whole
/// editor also interpolates the playhead, the Metal view and scroll positions.
struct TabPage<Selection: Hashable, Content: View>: View {
    let selection: Selection
    @ViewBuilder let content: Content

    var body: some View {
        ZStack(alignment: .topLeading) {
            content.id(selection).transition(Motion.tabPage)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .clipped()
        .animation(Motion.tabs, value: selection)
    }
}

private struct TabBounds: PreferenceKey {
    static let defaultValue: Anchor<CGRect>? = nil
    static func reduce(value: inout Anchor<CGRect>?, nextValue: () -> Anchor<CGRect>?) {
        if let next = nextValue() { value = next }
    }
}

private struct TabTarget: ViewModifier {
    let selected: Bool
    @State private var hovering = false

    func body(content: Content) -> some View {
        content
            .background {
                RoundedRectangle(cornerRadius: 5, style: .continuous)
                    .fill(hovering && !selected ? UI.hover.opacity(0.65) : .clear)
                    .animation(Motion.animation(UI.fade), value: hovering)
            }
            .contentShape(Rectangle())
            .onHover { hovering = $0 }
            .anchorPreference(key: TabBounds.self, value: .bounds) { selected ? $0 : nil }
    }
}

extension View {
    func tabRail() -> some View {
        padding(2)
            .background(RoundedRectangle(cornerRadius: 8).fill(UI.panel))
            .overlay(RoundedRectangle(cornerRadius: 8).stroke(UI.border))
    }

    /// Standalone pills can supply a namespace. Strips with a shared indicator
    /// only report their target rectangle so the same shape survives each click.
    @ViewBuilder
    func tabPill(
        selected: Bool, padding: CGFloat, height: CGFloat, cornerRadius: CGFloat = 6, gap: CGFloat,
        hitHeight: CGFloat?, id: String = "tab", in namespace: Namespace.ID? = nil
    ) -> some View {
        let pill = foregroundStyle(selected ? UI.text : UI.dim)
            .padding(.horizontal, padding).frame(height: height)
            .background {
                if selected, let namespace {
                    RoundedRectangle(cornerRadius: cornerRadius).fill(UI.selected)
                        .matchedGeometryEffect(id: id, in: namespace)
                }
            }
            .tabTarget(selected && namespace == nil)
            .padding(.horizontal, gap)
        if let hitHeight {
            pill.frame(height: hitHeight).hitArea()
        } else {
            pill.frame(maxHeight: .infinity).hitArea()
        }
    }

    func tabTarget(_ selected: Bool) -> some View {
        modifier(TabTarget(selected: selected))
    }

    /// Keep one highlight behind the buttons. A per-button matched geometry
    /// effect can disappear when AppKit replaces the selected button's label.
    func tabIndicator<Selection: Equatable>(for selection: Selection, radius: CGFloat = 6) -> some View {
        backgroundPreferenceValue(TabBounds.self) { anchor in
            GeometryReader { proxy in
                if let anchor {
                    let rect = proxy[anchor]
                    RoundedRectangle(cornerRadius: radius, style: .continuous).fill(UI.selected)
                        .frame(width: rect.width, height: rect.height)
                        .position(x: rect.midX, y: rect.midY)
                        .animation(Motion.tabs, value: selection)
                }
            }.allowsHitTesting(false).accessibilityHidden(true)
        }
        .transformPreference(TabBounds.self) { $0 = nil }
        .animation(Motion.tabs, value: selection)
    }
}

struct AnimatedTabs<Value: Hashable>: View {
    let options: [Value]
    @Binding var selection: Value
    var fill = false
    let title: (Value) -> String

    var body: some View {
        let layout = fill ? AnyLayout(HStackLayout(spacing: 0)) : AnyLayout(FlowLayout(spacing: 0))
        layout {
            ForEach(options, id: \.self) { option in
                let on = selection == option
                Button {
                    if !on { selection = option }
                } label: {
                    Text(title(option)).font(.system(size: 12, weight: .medium))
                        .lineLimit(1).minimumScaleFactor(0.85)
                        .frame(maxWidth: fill ? .infinity : nil)
                        .padding(.horizontal, fill ? 0 : 8)
                        .frame(height: 24)
                        .foregroundStyle(on ? UI.text : UI.dim)
                        .tabTarget(on).padding(1).contentShape(Rectangle())
                }
                .buttonStyle(.plain).cursor(.pointingHand)
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
        .tabIndicator(for: selection)
        .tabRail()
    }
}
