import SwiftUI

struct EditorSearchField: View {
    let placeholder: String
    var autofocus = false
    @Binding var query: String
    @FocusState private var focused: Bool

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass").font(.system(size: 11)).foregroundStyle(UI.faint)
            TextField(placeholder, text: $query).textFieldStyle(.plain).font(UI.font).foregroundStyle(UI.text)
                .focused($focused)
                .onExitCommand {
                    query = ""; focused = false
                }
            if !query.isEmpty {
                Button {
                    query = ""
                } label: {
                    Image(systemName: "xmark.circle.fill").font(.system(size: 11)).foregroundStyle(UI.dim)
                        .frame(width: 20, height: 20).hitArea()
                }
                .buttonStyle(.plain).cursor(.pointingHand).help("Clear search (Esc)").accessibilityLabel("Clear search")
            }
        }
        .fieldChrome(border: focused ? UI.focus.opacity(0.85) : UI.fieldBorder)
        .onClick(enabled: !focused) { _ in focused = true }
        .cursor(.iBeam)
        .onAppear { if autofocus { focused = true } }
    }
}
