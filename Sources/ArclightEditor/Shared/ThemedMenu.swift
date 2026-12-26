import AppKit
import SwiftUI

/// Shared trigger for compact action menus and value pickers. Keep long lists
/// scrollable even when the available space above or below the button is small.
struct ThemedMenu<Content: View>: View {
    let title: String
    var symbol: String? = nil
    var stretch = false
    var align = FastPopoverAlign.leading
    var edge = FastPopoverEdge.top
    var width: CGFloat = 238
    @ViewBuilder let content: (@escaping () -> Void) -> Content
    @Environment(\.isEnabled) private var enabled
    @State private var hover = false
    @State private var open = false

    var body: some View {
        Button {
            open.toggle()
        } label: {
            if let symbol {
                Image(systemName: symbol).font(UI.small).frame(width: 22, height: 22)
                    .background(open ? UI.selected : hover ? UI.hover : .clear, in: RoundedRectangle(cornerRadius: 5))
                    .hitArea()
            } else {
                HStack(spacing: 5) {
                    Text(title).lineLimit(1).font(UI.small)
                    if stretch { Spacer(minLength: 0) }
                    Image(systemName: "chevron.down").font(.system(size: 9, weight: .medium))
                        .foregroundStyle(UI.dim)
                }.fieldChrome(height: 24, border: open ? UI.focus : hover ? UI.dim : UI.fieldBorder)
            }
        }
        .buttonStyle(.plain).foregroundStyle(open ? UI.accent : UI.text)
        .accessibilityLabel(title)
        .cursor(enabled ? .pointingHand : .arrow)
        .onHover { hover = $0 && enabled }
        .fastPopover(isPresented: $open, edge: edge, align: align) {
            PopoverMenuList(width: width) { content { open = false } }
        }
    }
}

struct PopoverMenuList<Content: View>: View {
    var width: CGFloat = 238
    @ViewBuilder let content: () -> Content
    var body: some View {
        ViewThatFits(in: .vertical) {
            VStack(alignment: .leading, spacing: 1, content: content).fixedSize(horizontal: false, vertical: true)
            ScrollView { VStack(alignment: .leading, spacing: 1, content: content) }.frame(height: 440)
        }.frame(maxHeight: 440).fixedSize(horizontal: false, vertical: true).padding(6).frame(width: width)
    }
}

struct ThemedPicker<Value: Hashable>: View {
    let label: String
    @Binding var selection: Value
    let options: [Value]
    var stretch = false
    var align = FastPopoverAlign.trailing
    var width: CGFloat = 194
    let title: (Value) -> String

    var body: some View {
        ThemedMenu(title: title(selection), stretch: stretch, align: align, edge: .bottom, width: width) { dismiss in
            ForEach(options, id: \.self) { option in
                OptionRow(title: title(option), on: option == selection) {
                    dismiss()
                    if selection != option { selection = option }
                }
            }
        }
        .accessibilityLabel(label)
        .accessibilityValue(title(selection))
    }
}
