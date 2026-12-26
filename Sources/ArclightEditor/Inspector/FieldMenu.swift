import ArclightCore
import SwiftUI

/// Both kinds edit the same slot. Only the root can remove the animation shared
/// by its nested fields. Resetting an object keeps the object enabled.
struct FieldMenu: View {
    enum Kind { case value, object }
    let doc: EditorDocument
    let slot: Slot
    let kind: Kind
    @State private var popover = false
    @State private var editing = false
    @State private var hover = false

    private func write(_ value: JSONValue?) {
        popover = false
        doc.write(slot, value)
    }

    @ViewBuilder private var valueItems: some View {
        if slot.isSet {
            PopoverMenuRow(
                title: slot.field.defaultValue.map { "Reset to default (\($0.compactString))" } ?? "Remove",
                symbol: "arrow.uturn.backward"
            ) { write(nil) }
        } else if let value = slot.field.defaultValue {
            PopoverMenuRow(title: "Set to default (\(value.compactString))") { write(value) }
        }
        PopoverMenuDivider()
        PopoverMenuRow(title: "Copy value", symbol: "doc.on.doc") {
            popover = false
            NSPasteboard.general.copyText(
                slot.expr.map { "{\"expr\":\($0.debugDescription)}" } ?? slot.shown?.compactString ?? "")
        }
    }

    @ViewBuilder private var objectItems: some View {
        PopoverMenuRow(title: "Edit as JSON…", symbol: "curlybraces") { editing = true }
        PopoverMenuRow(title: "Reset all fields", symbol: "arrow.uturn.backward") { write(.object([:])) }
        PopoverMenuRow(title: "Remove \(slot.field.label.lowercased())", symbol: "trash", destructive: true) {
            write(nil)
        }
    }

    var body: some View {
        Button {
            editing = false
            popover.toggle()
        } label: {
            Image(systemName: "ellipsis").font(.system(size: 11))
                .foregroundStyle(hover || popover ? UI.text : UI.dim)
                .frame(width: 18, height: 22)
                .background(RoundedRectangle(cornerRadius: 4).fill(hover || popover ? UI.hover : .clear))
                .hitArea()
        }
        .buttonStyle(.plain).frame(width: 18).cursor(.pointingHand).onHover { hover = $0 }
        .helpIfPresent(kind == .object ? "More: edit as JSON, reset, remove" : slot.field.doc)
        .fastPopover(isPresented: $popover, edge: .leading, align: .leading) {
            if editing {
                JSONPopover(title: slot.field.label, text: slot.stored.map(prettyJSON) ?? "{}") { text in
                    guard let value = JSONValue.parse(text) else { return "Not valid JSON" }
                    doc.write(slot, value)
                    editing = false
                    popover = false
                    return nil
                } cancel: {
                    editing = false
                    popover = false
                }
            } else {
                VStack(alignment: .leading, spacing: 2) {
                    KeyEasingSection(doc: doc, slot: slot) { popover = false }
                    if slot.isTop && slot.rootAnimated {
                        PopoverMenuRow(title: "Remove animation (keep current)", symbol: "xmark.circle") {
                            popover = false
                            doc.clearAnimation(in: slot.host, slot.root)
                        }
                    }
                    switch kind {
                    case .value: valueItems
                    case .object: objectItems
                    }
                }
                .padding(6)
                .frame(width: kind == .object ? 235 : 240)
            }
        }
    }
}
