import SwiftUI

struct Hairline: View {
    var vertical = false
    var body: some View {
        Rectangle().fill(UI.border).frame(width: vertical ? 1 : nil, height: vertical ? nil : 1)
    }
}

struct SectionHeader: View {
    let title: String
    var trailing: AnyView? = nil
    var body: some View {
        HStack(spacing: 6) {
            SmallCapsLabel(title)
            Spacer()
            if let trailing { trailing }
        }
        .padding(.horizontal, 12).frame(height: 30)
    }
}

/// Borderless icon button with a hover background.
struct IconButton: View {
    let symbol: String
    var help: String = ""
    var active = false
    let action: () -> Void
    @State private var hover = false
    var body: some View {
        Button(action: {
            ClickTrace.fired("icon button \(symbol)"); action()
        }) {
            Image(systemName: symbol).font(.system(size: 11, weight: .medium))
                .foregroundStyle(active ? UI.accent : (hover ? UI.text : UI.dim))
                .frame(width: 24, height: 22)
                .background(RoundedRectangle(cornerRadius: 5).fill(hover || active ? UI.hover : .clear))
                .barHit()
        }
        .buttonStyle(TracedPlainButtonStyle(name: "icon \(symbol)"))
        .helpIfPresent(help)
        .onHover { hover = $0 }
        .cursor(.pointingHand)
    }
}

/// Subtle tactile press compression so compact icon buttons respond immediately on mouseDown.
struct PressScaleButtonStyle: ButtonStyle {
    var name: String = "press button"
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.93 : 1)
            .opacity(configuration.isPressed ? 0.78 : 1)
            .animation(.easeOut(duration: 0.08), value: configuration.isPressed)
            .onChange(of: configuration.isPressed) { _, on in ClickTrace.pressed(name, on) }
    }
}

/// Compact copy button with immediate press feedback and a green checkmark + "Copied" confirmation pill.
struct CopyIconButton: View {
    let help: String
    var showLabelWhenCopied = true
    var onCopiedChange: ((Bool) -> Void)? = nil
    let copy: () -> Void
    @State private var hover = false
    @State private var copied = false
    @State private var token = 0

    var body: some View {
        Button {
            ClickTrace.fired("copy icon button")
            copy()
            token += 1
            let current = token
            withMotion(Motion.snappy) { copied = true }
            onCopiedChange?(true)
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                guard token == current else { return }
                withMotion(UI.fade) { copied = false }
                onCopiedChange?(false)
            }
        } label: {
            HStack(spacing: 4) {
                Image(systemName: copied ? "checkmark" : "doc.on.doc")
                    .font(.system(size: copied ? 10 : 11, weight: copied ? .bold : .medium))
                    .foregroundStyle(copied ? UI.success : (hover ? UI.text : UI.dim))
                    .contentTransition(.symbolEffect(.replace))
                if copied && showLabelWhenCopied {
                    Text("Copied")
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(UI.success)
                        .transition(.opacity.combined(with: .scale(scale: 0.92, anchor: .leading)))
                }
            }
            .padding(.horizontal, copied && showLabelWhenCopied ? 6 : 0)
            .frame(minWidth: 24)
            .frame(height: 22)
            .background(
                RoundedRectangle(cornerRadius: 5)
                    .fill(copied ? UI.success.opacity(0.14) : (hover ? UI.hover : .clear))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 5)
                    .strokeBorder(copied ? UI.success.opacity(0.32) : .clear, lineWidth: 1)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(PressScaleButtonStyle(name: "copy icon"))
        .helpIfPresent(copied ? "Copied!" : help)
        .onHover { hover = $0 }
        .cursor(.pointingHand)
    }
}

extension View {
    /// Applies `.help` only when `text` is non-empty so blank help strings don't suppress ancestor/sibling tooltips.
    @ViewBuilder func helpIfPresent(_ text: String) -> some View {
        if text.isEmpty { self } else { self.help(text) }
    }
}

/// Guards transient popovers against the AppKit `mouseDown`-dismiss + `mouseUp`-toggle race so clicking an open
/// trigger closes its popover cleanly instead of immediately reopening it.
struct PopoverToggle: Equatable {
    var isPresented = false
    private var closedAt: Date = .distantPast

    mutating func toggle() {
        if isPresented {
            isPresented = false
            closedAt = Date()
        } else if Date().timeIntervalSince(closedAt) > 0.25 {
            isPresented = true
        }
    }

    mutating func dismiss() {
        isPresented = false
        closedAt = Date()
    }

    mutating func setPresented(_ next: Bool) {
        if isPresented && !next { closedAt = Date() }
        isPresented = next
    }
}

extension Binding where Value == PopoverToggle {
    var presented: Binding<Bool> {
        Binding<Bool>(
            get: { wrappedValue.isPresented },
            set: { wrappedValue.setPresented($0) }
        )
    }
}

/// Plain bordered text field used throughout the inspector.
struct FieldBox<Content: View>: View {
    @ViewBuilder let content: Content
    var body: some View {
        content
            .textFieldStyle(.plain).font(UI.mono).foregroundStyle(UI.text)
            .padding(.horizontal, 8).frame(minHeight: 26)
            .background(RoundedRectangle(cornerRadius: 6).fill(UI.field))
            .overlay(RoundedRectangle(cornerRadius: 6).stroke(UI.fieldBorder, lineWidth: 1))
    }
}

/// Primary (white) and secondary (outlined) buttons.
struct PillButtonStyle: ButtonStyle {
    var primary = false
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 12, weight: .medium))
            .foregroundStyle(primary ? UI.onAccent : UI.text)
            .padding(.horizontal, 12).frame(height: 28)
            .background(RoundedRectangle(cornerRadius: 6).fill(primary ? UI.accent : UI.raised))
            .overlay(RoundedRectangle(cornerRadius: 6).stroke(primary ? .clear : UI.border, lineWidth: 1))
            .barHit()
            .opacity(configuration.isPressed ? 0.75 : 1)
            .onChange(of: configuration.isPressed) { _, on in ClickTrace.pressed("pill button", on) }
            .cursor(.pointingHand)
    }
}

/// Arclight-themed plain text field inside `FieldBox` with a warm focus border instead of system blue.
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
            .padding(.horizontal, 8).frame(minHeight: 26)
            .background(RoundedRectangle(cornerRadius: 6).fill(UI.field))
            .overlay(
                RoundedRectangle(cornerRadius: 6)
                    .stroke(focused ? UI.accent.opacity(0.6) : UI.fieldBorder, lineWidth: 1)
            )
            .focused($focused)
            .onSubmit(onSubmit)
            .cursor(.iBeam)
    }
}

/// Arclight-themed secure field inside `FieldBox` with a warm focus border instead of system blue.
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
            .padding(.horizontal, 8).frame(minHeight: 26)
            .background(RoundedRectangle(cornerRadius: 6).fill(UI.field))
            .overlay(
                RoundedRectangle(cornerRadius: 6)
                    .stroke(focused ? UI.accent.opacity(0.6) : UI.fieldBorder, lineWidth: 1)
            )
            .focused($focused)
            .onSubmit(onSubmit)
            .cursor(.iBeam)
    }
}

/// Arclight-themed compact switch using `UI.accent` rather than macOS system blue.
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

/// Selectable pill chip replacing raw macOS system-blue checkboxes in dark theme surfaces.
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

/// Unified hoverable compact trigger chip used across the chat header and composer toolbar.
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
