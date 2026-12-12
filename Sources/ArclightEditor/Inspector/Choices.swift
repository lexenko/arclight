import AppKit
import SwiftUI

/// Dropdown styled like a field, opening a snappy custom Arclight popover instead of a native `NSMenu`.
struct ChoiceField: View {
    let value: String
    let options: [String]
    let commit: (String) -> Void
    @State private var popover = PopoverToggle()

    var body: some View {
        FieldButton(action: { popover.toggle() }) {
            Text(value).font(UI.mono).foregroundStyle(UI.text).lineLimit(1).truncationMode(.tail)
        }
        .fastPopover(isPresented: $popover.presented, edge: .leading, align: .leading) {
            VStack(alignment: .leading, spacing: 2) {
                ForEach(options, id: \.self) { o in
                    OptionRow(title: o, on: o == value) {
                        commit(o)
                        popover.dismiss()
                    }
                }
            }
            .padding(6)
            .frame(minWidth: 160, maxWidth: 240)
        }
    }
}

/// One-line preview of JSON / an expression; click to edit in a code popover.
struct CodeField: View {
    let title: String
    let text: String
    let badge: String
    /// Returns an error message to keep the editor open, or nil on success.
    let apply: (String) -> String?
    @State private var popover = PopoverToggle()

    var body: some View {
        Button {
            popover.toggle()
        } label: {
            HStack(spacing: 6) {
                Text(badge).font(.system(size: 9.5, weight: .bold, design: .monospaced)).foregroundStyle(UI.dim)
                Text(text.replacingOccurrences(of: "\n", with: " ").replacingOccurrences(of: "  ", with: ""))
                    .font(UI.mono).foregroundStyle(UI.text).lineLimit(1).truncationMode(.tail)
                Spacer(minLength: 0)
            }
            .fieldChrome()
        }
        .buttonStyle(.plain).cursor(.pointingHand).help("Click to edit as JSON")
        .fastPopover(isPresented: $popover.presented, edge: .leading, align: .leading) {
            JSONPopover(title: title, text: text) { str in
                let e = apply(str)
                if e == nil { popover.dismiss() }
                return e
            } cancel: {
                popover.dismiss()
            }
        }
    }
}

/// Segmented control for a few options (smooth sliding active pill).
struct SegmentedChoice: View {
    let value: String?
    let options: [String]
    var dimmed = false
    let commit: (String) -> Void
    @Namespace private var ns

    var body: some View {
        HStack(spacing: 2) {
            ForEach(Array(options.enumerated()), id: \.offset) { _, o in
                segment(o)
            }
        }
        .padding(2)
        .frame(height: UI.rowHeight)
        .background(RoundedRectangle(cornerRadius: 6).fill(UI.field))
        .overlay(RoundedRectangle(cornerRadius: 6).stroke(UI.fieldBorder, lineWidth: 1))
        .animation(Motion.snappy, value: value)
    }

    private func segment(_ o: String) -> some View {
        let on = o == value
        return Button {
            withMotion(Motion.snappy) { commit(o) }
        } label: {
            Text(o).font(.system(size: 11, weight: on ? .semibold : .regular)).lineLimit(1).minimumScaleFactor(0.8)
                .foregroundStyle(on ? (dimmed ? UI.label2 : UI.onAccent) : UI.label2)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background {
                    if on {
                        RoundedRectangle(cornerRadius: 4)
                            .fill(dimmed ? UI.selected : UI.accent)
                            .matchedGeometryEffect(id: "seg", in: ns)
                    }
                }
                .hitArea()
        }
        .buttonStyle(.plain).cursor(.pointingHand)
    }
}

/// Custom themed on/off switch.
struct SwitchField: View {
    let value: Bool
    let commit: (Bool) -> Void
    var body: some View {
        ThemedSwitch(isOn: Binding(get: { value }, set: { commit($0) }))
    }
}

extension View {
    /// Greys out a widget that shows a default (the field isn't set yet; editing it adds it).
    func defaulted(_ on: Bool) -> some View { opacity(on ? 0.5 : 1) }
}
