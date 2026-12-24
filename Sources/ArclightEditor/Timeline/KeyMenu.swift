import ArclightCore
import SwiftUI

struct KeyMenu: View {
    let doc: EditorDocument
    let keys: Set<KeyRef>
    let dismiss: () -> Void
    @State private var easing = false
    private static let easings = [
        "linear", "hold", "outExpo", "outCubic", "inOutCubic", "inCubic", "outBack", "spring", "inOutSine", "outQuart",
    ]

    var body: some View {
        let ui = doc.timelineUI
        if easing {
            let common = KeyEdit.commonEase(doc.scene, keys)
            PopoverMenuRow(title: "Back", symbol: "chevron.left") { easing = false }
            ForEach(Self.easings, id: \.self) { n in
                PopoverMenuRow(title: n, checked: common == n) {
                    dismiss()
                    ui.selectedKeys = keys
                    doc.setEase(keys, n)
                }
            }
        } else {
            if !keys.isEmpty {
                PopoverMenuRow(
                    title: keys.count == 1 ? "Easing" : "Easing (\(keys.count) keys)", symbol: "waveform.path",
                    hasSubmenu: true
                ) { easing = true }
                PopoverMenuRow(
                    title: keys.count == 1 ? "Copy Keyframe" : "Copy \(keys.count) Keyframes", symbol: "doc.on.doc"
                ) {
                    dismiss(); doc.copyKeys(keys)
                }
            }
            PopoverMenuRow(title: "Paste Keyframes at Playhead", symbol: "clipboard", disabled: ui.clipboard == nil) {
                dismiss(); doc.pasteKeys()
            }
            if !keys.isEmpty {
                PopoverMenuDivider()
                PopoverMenuRow(
                    title: keys.count == 1 ? "Delete Keyframe" : "Delete \(keys.count) Keyframes", symbol: "trash",
                    destructive: true
                ) {
                    dismiss()
                    doc.edit { $0 = KeyEdit.delete($0, keys) }
                    ui.selectedKeys.subtract(keys)
                }
            }
        }
    }
}
