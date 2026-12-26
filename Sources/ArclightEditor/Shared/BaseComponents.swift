import ArclightCore
import SwiftUI

extension View {
    func fieldChrome(height: CGFloat = UI.rowHeight, border: Color = UI.fieldBorder) -> some View {
        padding(.horizontal, 8).frame(height: height)
            .background(RoundedRectangle(cornerRadius: 6).fill(UI.field))
            .overlay(RoundedRectangle(cornerRadius: 6).stroke(border, lineWidth: 1))
            .hitArea()
    }

    func popoverChrome(width: CGFloat? = nil) -> some View {
        padding(14).frame(width: width).background(UI.panel)
    }

    func outlinedChip(
        hover: Bool, on: Bool = false, padding: CGFloat = 8, height: CGFloat = 22, cornerRadius: CGFloat = 5
    ) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius)
        return foregroundStyle(on ? UI.onAccent : hover ? UI.text : UI.label2)
            .padding(.horizontal, padding).frame(height: height)
            .background(shape.fill(on ? UI.accent : hover ? UI.hover : UI.raised))
            .overlay(shape.stroke(on ? .clear : UI.border, lineWidth: 1))
            .barHit()
    }
}

struct FieldButton<Label: View>: View {
    var spacing: CGFloat? = nil
    var height: CGFloat = UI.rowHeight
    var border: Color = UI.fieldBorder
    let action: () -> Void
    @ViewBuilder let label: Label

    var body: some View {
        Button(action: action) {
            HStack(spacing: spacing) {
                label
                Spacer(minLength: 0)
                Image(systemName: "chevron.up.chevron.down").font(.system(size: 9)).foregroundStyle(UI.dim)
            }
            .fieldChrome(height: height, border: border)
        }
        .buttonStyle(.plain).cursor(.pointingHand)
    }
}

struct HoverButtonStyle: ButtonStyle {
    var name = "button"
    var on = false
    var padding: CGFloat = 8
    var height: CGFloat = 22
    var cornerRadius: CGFloat = 5

    func makeBody(configuration: Configuration) -> some View {
        HoverButtonBody(configuration: configuration, style: self)
    }
}

private struct HoverButtonBody: View {
    let configuration: ButtonStyleConfiguration
    let style: HoverButtonStyle
    @State private var hover = false

    var body: some View {
        configuration.label
            .outlinedChip(
                hover: hover, on: style.on, padding: style.padding, height: style.height,
                cornerRadius: style.cornerRadius
            )
            .onHover { hover = $0 }
            .onChange(of: configuration.isPressed) { _, on in ClickTrace.pressed(style.name, on) }
            .cursor(.pointingHand)
    }
}

struct OptionRow: View {
    let title: String
    var detail: String = ""
    let on: Bool
    var swatch: StyleProfile? = nil
    let action: () -> Void
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Image(systemName: on ? "checkmark.circle.fill" : "circle").font(.system(size: 12))
                    .foregroundStyle(on ? UI.accent : UI.faint)
                if let swatch { StyleSwatch(style: swatch) }
                VStack(alignment: .leading, spacing: 1) {
                    Text(title).font(UI.font.weight(on ? .semibold : .regular)).foregroundStyle(UI.text)
                        .lineLimit(1).truncationMode(.tail)
                    if !detail.isEmpty {
                        Text(detail).font(.system(size: 10.5)).foregroundStyle(UI.dim).lineLimit(2)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 6).padding(.vertical, 5)
            .background(RoundedRectangle(cornerRadius: 6).fill(on ? UI.selected : hover ? UI.hover : .clear))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain).cursor(.pointingHand).onHover { hover = $0 }
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}

struct SmallCapsLabel: View {
    let text: String
    var color: Color = UI.dim
    init(_ text: String, color: Color = UI.dim) { self.text = text; self.color = color }
    var body: some View {
        Text(text.uppercased()).font(UI.label).tracking(0.8).foregroundStyle(color)
    }
}

struct DisclosureButton<Label: View>: View {
    let open: Bool
    var chevronSize: CGFloat = 8.5
    var spacing: CGFloat = 5
    let toggle: () -> Void
    @ViewBuilder let label: Label

    var body: some View {
        Button(action: toggle) {
            HStack(spacing: spacing) {
                Image(systemName: "chevron.right").font(.system(size: chevronSize, weight: .bold)).foregroundStyle(
                    UI.faint
                )
                .rotationEffect(.degrees(open ? 90 : 0))
                label
                Spacer(minLength: 0)
            }
            .hitArea()
        }
        .buttonStyle(.plain).cursor(.pointingHand)
    }
}
