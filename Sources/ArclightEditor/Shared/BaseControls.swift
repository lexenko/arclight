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

struct IconButton: View {
    let symbol: String
    var help: String = ""
    var active = false
    let action: () -> Void
    @Environment(\.isEnabled) private var enabled
    @State private var hover = false
    var body: some View {
        Button(action: {
            ClickTrace.fired("icon button \(symbol)"); action()
        }) {
            Image(systemName: symbol).font(.system(size: 11, weight: .medium))
                .foregroundStyle(active ? UI.focus : (hover ? UI.text : UI.dim))
                .frame(width: 24, height: 22)
                .background(
                    RoundedRectangle(cornerRadius: 5).fill(active ? UI.focus.opacity(0.14) : hover ? UI.hover : .clear)
                )
                .barHit()
        }
        .buttonStyle(TracedPlainButtonStyle(name: "icon \(symbol)"))
        .helpIfPresent(help)
        .accessibilityLabel(help.isEmpty ? symbol : help)
        .onHover { hover = enabled && $0 }
        .cursor(enabled ? .pointingHand : .arrow)
    }
}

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
    @ViewBuilder func helpIfPresent(_ text: String) -> some View {
        if text.isEmpty { self } else { self.help(text) }
    }
}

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

struct PillButtonStyle: ButtonStyle {
    var primary = false
    var compact = false
    func makeBody(configuration: Configuration) -> some View {
        PillButtonBody(configuration: configuration, primary: primary, compact: compact)
    }

    private struct PillButtonBody: View {
        let configuration: Configuration
        let primary: Bool
        let compact: Bool
        @State private var hover = false
        @Environment(\.isEnabled) private var enabled

        var body: some View {
            configuration.label
                .font(.system(size: compact ? 11.5 : 12, weight: .medium))
                .foregroundStyle(primary ? UI.onAccent : UI.text)
                .padding(.horizontal, compact ? 7 : 12).frame(height: compact ? 24 : 28)
                .background(
                    RoundedRectangle(cornerRadius: 6).fill(
                        primary ? UI.accent : (hover && enabled ? UI.hover : UI.raised))
                )
                .overlay(RoundedRectangle(cornerRadius: 6).stroke(primary ? .clear : UI.border, lineWidth: 1))
                .barHit()
                .onHover { hover = $0 }
                .animation(Motion.animation(UI.fade), value: hover)
                .opacity(!enabled ? 0.45 : (configuration.isPressed ? 0.75 : (primary && hover ? 0.88 : 1)))
                .onChange(of: configuration.isPressed) { _, on in ClickTrace.pressed("pill button", on) }
                .cursor(enabled ? .pointingHand : .arrow)
        }
    }
}
