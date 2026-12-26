import ArclightCore
import SwiftUI

struct LayerRowActions: View {
    let doc: EditorDocument
    let node: Node
    let notes: NotePresenter?
    let rename: () -> Void
    let dismiss: () -> Void

    var body: some View {
        let id = node.id
        let ids = doc.targets(id)
        let many = ids.count > 1
        let hidden = node.props["visible"] == .value(false)
        let locked = doc.isLockedDirect(id)
        let solo = doc.soloIds.contains(id)
        TimelineMomentAction(doc: doc, target: .layer(id), dismiss: dismiss)
        if Pref.chatEnabled {
            PopoverMenuRow(title: many ? "Add notes to layers…" : "Add note…", symbol: "bubble.left") {
                dismiss()
                notes?.begin(doc.chat, doc.layerNoteReferences(ids.sorted()))
            }
        }
        PopoverMenuRow(title: "Rename", symbol: "pencil", disabled: many) {
            dismiss(); rename()
        }
        PopoverMenuRow(title: "Duplicate", symbol: "plus.square.on.square") {
            dismiss()
            doc.selection = id; doc.duplicateSelection()
        }
        PopoverMenuRow(title: "Copy", symbol: "doc.on.doc") {
            dismiss()
            doc.selection = id; doc.copySelection()
        }
        PopoverMenuDivider()
        PopoverMenuRow(title: many ? "Group \(ids.count) Layers" : "Group", symbol: "square.stack") {
            dismiss()
            doc.groupSelection(ids)
        }
        if ids.contains(where: { doc.scene.node($0)?.type == "group" }) {
            PopoverMenuRow(title: "Ungroup", symbol: "square.on.square") {
                dismiss(); doc.ungroupSelection(ids)
            }
        }
        PopoverMenuRow(title: "Bring Forward", symbol: "arrow.up") {
            dismiss(); doc.reorderLayer(id, forward: true)
        }
        PopoverMenuRow(title: "Send Backward", symbol: "arrow.down") {
            dismiss(); doc.reorderLayer(id, forward: false)
        }
        PopoverMenuDivider()
        PopoverMenuRow(title: locked ? "Unlock" : "Lock", symbol: locked ? "lock.open" : "lock") {
            dismiss(); doc.setLocked(ids, !locked)
        }
        PopoverMenuRow(title: solo ? "Unsolo" : "Solo", symbol: "scope") {
            dismiss(); doc.toggleSolo(ids)
        }
        PopoverMenuRow(title: hidden ? "Show" : "Hide", symbol: hidden ? "eye" : "eye.slash") {
            dismiss(); doc.setHidden(ids, !hidden)
        }
        HStack(spacing: 7) {
            ForEach(LayerLabel.names, id: \.self) { name in
                Button {
                    dismiss(); doc.setLabel(ids, name)
                } label: {
                    Circle().fill(LayerLabel.color(name) ?? UI.dim).frame(width: 16, height: 16)
                        .overlay { if LayerLabel.name(node) == name { Circle().strokeBorder(UI.text, lineWidth: 2) } }
                }.buttonStyle(.plain).cursor(.pointingHand).help(name.capitalized).accessibilityLabel("Label \(name)")
            }
            Button {
                dismiss(); doc.setLabel(ids, nil)
            } label: {
                Image(systemName: "circle.slash").foregroundStyle(UI.dim)
            }
            .buttonStyle(.plain).cursor(.pointingHand).help("Clear label").accessibilityLabel("Clear label")
        }.padding(8)
        PopoverMenuDivider()
        PopoverMenuRow(title: "Clear Keyframes", symbol: "diamond", destructive: true) {
            dismiss()
            for i in ids { doc.clearAllAnimation(i) }
        }
        PopoverMenuRow(title: "Delete", symbol: "trash", destructive: true) {
            dismiss(); doc.deleteLayers(ids)
        }
    }
}
