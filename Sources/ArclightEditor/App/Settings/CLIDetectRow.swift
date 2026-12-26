import SwiftUI

struct CLIDetectRow: View {
    let placeholder: String
    let notFound: String
    @Binding var path: String
    let found: String?
    let checking: Bool
    let detect: () -> Void
    @State private var editing = false

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let found, !editing {
                Button {
                    editing = true
                } label: {
                    HStack(spacing: 6) {
                        StatusDot(color: UI.success)
                        Text(found).font(UI.small).foregroundStyle(UI.label2).lineLimit(1).truncationMode(.middle)
                        Image(systemName: "pencil").font(UI.small).foregroundStyle(UI.dim)
                    }.frame(minHeight: 22).contentShape(Rectangle())
                }.buttonStyle(.plain).cursor(.pointingHand).help("Change the command path or check again")
                    .accessibilityLabel("Edit command path").accessibilityValue(found)
            } else {
                HStack(spacing: 8) {
                    ThemedTextField(placeholder: placeholder, text: $path, mono: true, onSubmit: detect)
                        .frame(maxWidth: 300)
                    Button("Detect", action: detect)
                        .buttonStyle(PillButtonStyle())
                        .disabled(checking)
                }
                HStack(spacing: 6) {
                    StatusDot(color: found == nil ? UI.faint : UI.success)
                    Text(checking ? "Looking…" : found ?? notFound)
                        .font(UI.small).foregroundStyle(UI.label2).lineLimit(1).truncationMode(.middle)
                }
            }
        }
        .onChange(of: checking) { _, busy in if !busy && found != nil { editing = false } }
    }
}
