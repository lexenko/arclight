import ArclightCore
import SwiftUI

extension EditorDocument {
    func setSharedRoom(_ preset: RoomSpace.Preset?) {
        edit(grow: false) { scene in
            guard let preset else {
                scene.room = nil
                return
            }
            // Keep explicit adjustments. Unset fields follow the new preset's defaults.
            var room = scene.room ?? RoomSpace()
            room.preset = preset
            scene.room = room
        }
    }

    func setSharedRoomAmount(_ amount: Double?) {
        if let amount, !amount.isFinite || !(0...1).contains(amount) { return }
        edit(grow: false) { $0.room?.mix = amount }
    }
}

struct SharedRoomControls: View {
    let doc: EditorDocument
    @State private var draft: Double?

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("Preset").font(UI.small).foregroundStyle(UI.label2)
                Spacer()
                ThemedPicker(
                    label: "Shared room preset",
                    selection: Binding(get: { doc.scene.room?.preset }, set: { doc.setSharedRoom($0) }),
                    options: [nil] + RoomSpace.Preset.allCases.map(Optional.some),
                    stretch: true
                ) { $0?.rawValue.capitalized ?? "Off" }
                .frame(width: 138)
            }
            .help("Give clips the same natural echo. Adjust each clip’s contribution in Clip controls.")
            if let room = doc.scene.room {
                let amount = (draft ?? room.effectiveMix).formatted(.percent.precision(.fractionLength(0)))
                HStack(spacing: 6) {
                    Text("Amount").font(UI.small).foregroundStyle(UI.dim)
                    ThemedSlider(
                        value: Binding(
                            get: { draft ?? room.effectiveMix },
                            set: { value in
                                let snapped = (value * 100).rounded() / 100
                                if draft != nil { draft = snapped } else { doc.setSharedRoomAmount(snapped) }
                            }
                        ),
                        in: 0...1, step: 0.01,
                        onEditingChanged: { editing in
                            // Render the mix once per drag, while keeping keyboard adjustments immediate.
                            if editing {
                                draft = room.effectiveMix
                            } else if let value = draft {
                                draft = nil
                                if value != room.effectiveMix { doc.setSharedRoomAmount(value) }
                            }
                        }
                    )
                    .accessibilityLabel("Shared room amount")
                    .accessibilityValue(amount)
                    Text(amount)
                        .font(UI.monoSmall).foregroundStyle(UI.text)
                        .frame(width: 40, alignment: .trailing)
                    IconButton(symbol: "arrow.counterclockwise", help: "Reset to the preset’s original amount") {
                        doc.setSharedRoomAmount(nil)
                    }
                    .disabled(room.mix == nil)
                    .accessibilityLabel("Reset room amount")
                }
                if doc.scene.duration > 180 {
                    Text("Long scenes play without the shared room. Export includes it.")
                        .font(UI.small).foregroundStyle(UI.isDark ? UI.warning : UI.text)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .padding(.horizontal, UI.inset).padding(.vertical, 10)
        .onChange(of: doc.scene.id) { _, _ in draft = nil }
        .onChange(of: doc.scene.room) { _, _ in draft = nil }
        .onDisappear { draft = nil }
    }
}
