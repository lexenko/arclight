import ArclightCore
import SwiftUI

struct SoundCompareControls: View {
    let doc: EditorDocument
    let comparison: SoundComparisonState
    let close: () -> Void
    @State private var overwrite = false

    var body: some View {
        let changes = doc.soundChangeSummary
        let disabled = doc.soundRestoreDisabledReason
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Compare sound").font(UI.font.weight(.semibold))
                Spacer()
                Button("End comparison") {
                    close()
                    doc.endSoundComparison()
                }.buttonStyle(.plain).font(UI.small).foregroundStyle(UI.label2).cursor(.pointingHand)
                    .help("Discard A and keep the current scene")
            }
            if let range = comparison.window, comparison.active {
                Text("\(TransportBar.timecode(range.lowerBound)) – \(TransportBar.timecode(range.upperBound))")
                    .font(UI.mono).foregroundStyle(UI.label2)
            }
            if let error = comparison.error {
                Text(error).font(UI.small).foregroundStyle(UI.warning)
            } else if let match = comparison.match, !comparison.originalLevels {
                Text(match.status.label).font(UI.small).foregroundStyle(match.status.isMatched ? UI.label2 : UI.warning)
            }
            if comparison.isWindowPreview {
                Text("Window preview. Whole-scene loudness applies on export.").font(UI.small).foregroundStyle(UI.dim)
            }
            ThemedCheckbox(
                "Play at original levels",
                isOn: Binding(
                    get: { comparison.originalLevels }, set: { comparison.originalLevels = $0 })
            )
            .font(UI.small)
            .help("Turn off loudness matching for this comparison. Export stays unchanged.")
            Hairline()
            Text(changes.isEmpty ? "No changes since A" : changes)
                .font(UI.font.weight(.medium)).foregroundStyle(UI.text)
            Text(
                "A holds the scene’s sound until you leave Sound or switch scenes. Restore replaces the full mix and keeps picture edits."
            )
            .font(UI.small).foregroundStyle(UI.label2).fixedSize(horizontal: false, vertical: true)
            if overwrite {
                Text("Replace A with the current mix?").font(UI.small)
                HStack {
                    Button("Cancel") { overwrite = false }
                    Spacer()
                    Button("Replace A") {
                        doc.captureSoundBaseline(); close()
                    }
                    .buttonStyle(PillButtonStyle(primary: true, compact: true))
                }
            } else {
                HStack {
                    Button("Update A") { overwrite = true }.disabled(changes.isEmpty)
                    Spacer()
                    Button("Restore sound from A") {
                        if doc.restoreSoundBaseline() { close(); doc.flash("Sound restored · ⌘Z to undo") }
                    }.buttonStyle(PillButtonStyle(primary: true, compact: true))
                        .disabled(disabled != nil)
                }
                if let disabled, !changes.isEmpty {
                    Text(disabled).font(UI.small).foregroundStyle(UI.warning).fixedSize(
                        horizontal: false, vertical: true)
                }
            }
        }.buttonStyle(PillButtonStyle(compact: true))
            .foregroundStyle(UI.text).padding(UI.inset)
    }
}
