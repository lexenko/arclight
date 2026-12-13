import SwiftUI

extension View {
    func fieldFocusChrome(focused: Bool) -> some View {
        padding(.horizontal, 8).frame(minHeight: 26)
            .background(RoundedRectangle(cornerRadius: 6).fill(UI.field))
            .overlay(
                RoundedRectangle(cornerRadius: 6)
                    .stroke(focused ? UI.accent.opacity(0.6) : UI.fieldBorder, lineWidth: 1)
            )
            .cursor(.iBeam)
    }
}

struct ThemedTextField: View {
    let placeholder: String
    @Binding var text: String
    var mono = false
    var onSubmit: () -> Void = {}
    @FocusState private var focused: Bool

    var body: some View {
        TextField(placeholder, text: $text)
            .textFieldStyle(.plain)
            .font(mono ? UI.monoSmall : UI.font)
            .foregroundStyle(UI.text)
            .fieldFocusChrome(focused: focused)
            .focused($focused)
            .onSubmit(onSubmit)
    }
}

struct ThemedSecureField: View {
    let placeholder: String
    @Binding var text: String
    var onSubmit: () -> Void = {}
    @FocusState private var focused: Bool

    var body: some View {
        SecureField(placeholder, text: $text)
            .textFieldStyle(.plain)
            .font(UI.monoSmall)
            .foregroundStyle(UI.text)
            .fieldFocusChrome(focused: focused)
            .focused($focused)
            .onSubmit(onSubmit)
    }
}

struct ThemedSwitch: View {
    @Binding var isOn: Bool

    var body: some View {
        Button {
            withMotion(Motion.snappy) { isOn.toggle() }
        } label: {
            ZStack(alignment: isOn ? .trailing : .leading) {
                Capsule()
                    .fill(isOn ? UI.accent : UI.raised)
                    .overlay(Capsule().stroke(isOn ? .clear : UI.border, lineWidth: 1))
                Circle()
                    .fill(isOn ? UI.onAccent : UI.label2)
                    .frame(width: 13, height: 13)
                    .padding(2)
            }
            .frame(width: 30, height: 17)
            .contentShape(Capsule())
        }
        .buttonStyle(.plain).cursor(.pointingHand)
    }
}

struct ThemedCheckbox<Label: View>: View {
    @Binding var isOn: Bool
    @ViewBuilder let label: Label
    @State private var hover = false

    init(isOn: Binding<Bool>, @ViewBuilder label: () -> Label) {
        _isOn = isOn
        self.label = label()
    }

    init(_ title: String, isOn: Binding<Bool>) where Label == Text {
        _isOn = isOn
        self.label = Text(title).font(UI.font).foregroundStyle(UI.text)
    }

    var body: some View {
        Button {
            withMotion(Motion.snappy) { isOn.toggle() }
        } label: {
            HStack(spacing: 7) {
                RoundedRectangle(cornerRadius: 4, style: .continuous)
                    .fill(isOn ? UI.accent : (hover ? UI.hover : UI.field))
                    .overlay(
                        RoundedRectangle(cornerRadius: 4, style: .continuous)
                            .strokeBorder(isOn ? .clear : UI.fieldBorder, lineWidth: 1)
                    )
                    .overlay {
                        if isOn {
                            Image(systemName: "checkmark")
                                .font(.system(size: 8.5, weight: .bold))
                                .foregroundStyle(UI.onAccent)
                        }
                    }
                    .frame(width: 14, height: 14)
                label
            }
            .hitArea()
        }
        .buttonStyle(.plain).cursor(.pointingHand).onHover { hover = $0 }
    }
}

struct ChipToggle: View {
    let title: String
    @Binding var isOn: Bool
    @State private var hover = false

    var body: some View {
        Button {
            isOn.toggle()
        } label: {
            HStack(spacing: 4) {
                if isOn {
                    Image(systemName: "checkmark").font(.system(size: 8.5, weight: .bold))
                }
                Text(title).font(UI.small.weight(isOn ? .medium : .regular))
            }
            .outlinedChip(hover: hover, on: isOn, padding: 8, height: 22, cornerRadius: 6)
        }
        .buttonStyle(.plain).cursor(.pointingHand).onHover { hover = $0 }
    }
}

struct HeaderChip<Label: View>: View {
    var raised = false
    var active = false
    let action: () -> Void
    @ViewBuilder let label: Label
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            label
                .foregroundStyle(hover || active ? UI.text : UI.label2)
                .padding(.horizontal, 7).frame(height: 24)
                .background(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(active ? UI.selected : hover ? UI.hover : raised ? UI.raised.opacity(0.8) : .clear)
                )
                .contentShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
        }
        .buttonStyle(.plain).cursor(.pointingHand).onHover { hover = $0 }
    }
}
