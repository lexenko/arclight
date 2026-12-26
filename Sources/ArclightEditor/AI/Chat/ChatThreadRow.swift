import ArclightCore
import SwiftUI

struct ChatThreadRow: View {
    let summary: ChatTranscript.Summary
    let front: Bool
    let status: ChatController.Status
    let renaming: Bool
    @Binding var name: String
    var nameFocused: FocusState<Bool>.Binding
    var titleLines = 1
    let openRow: () -> Void
    var startRename: (() -> Void)? = nil
    let commitRename: () -> Void
    var deleteRow: (() -> Void)? = nil
    @State private var hover = false

    private static let dateFormatter: DateFormatter = {
        let f = DateFormatter()
        f.doesRelativeDateFormatting = true
        f.dateStyle = .short
        f.timeStyle = .short
        return f
    }()

    private static func date(_ d: Date) -> String { dateFormatter.string(from: d) }

    var body: some View {
        HStack(alignment: titleLines > 1 ? .top : .center, spacing: 6) {
            Button(action: openRow) {
                HStack(alignment: titleLines > 1 ? .top : .center, spacing: 8) {
                    dot.frame(width: 8).padding(.top, titleLines > 1 ? 5 : 0)
                    VStack(alignment: .leading, spacing: titleLines > 1 ? 2 : 1) {
                        if renaming {
                            TextField("Name", text: $name)
                                .textFieldStyle(.plain).font(UI.font).foregroundStyle(UI.text)
                                .focused(nameFocused)
                                .onSubmit(commitRename)
                        } else {
                            Text(summary.title)
                                .font(UI.font.weight(titleLines == 1 && front ? .semibold : .regular))
                                .foregroundStyle(titleLines > 1 && !front ? UI.label2 : UI.text)
                                .lineLimit(titleLines)
                                .truncationMode(.tail)
                                .fixedSize(horizontal: false, vertical: titleLines > 1)
                        }
                        Text(caption).font(.system(size: 10.5))
                            .foregroundStyle(status == .failed ? UI.danger : UI.faint)
                            .lineLimit(1)
                    }
                    Spacer(minLength: startRename != nil ? 4 : 0)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(renaming)
            if let startRename, let deleteRow {
                HStack(spacing: 2) {
                    IconButton(symbol: "pencil", help: "Rename thread", action: startRename)
                    IconButton(symbol: "trash", help: "Delete thread", action: deleteRow)
                }
                .opacity(hover && !renaming ? 1 : 0)
                .allowsHitTesting(hover && !renaming)
            }
        }
        .padding(.horizontal, 8).padding(.vertical, titleLines > 1 ? 7 : 6)
        .background(
            RoundedRectangle(cornerRadius: titleLines > 1 ? 7 : 6)
                .fill(front ? UI.selected : hover ? UI.hover : .clear)
        )
        .cursor(renaming ? .arrow : .pointingHand)
        .onHover { hover = $0 }
    }

    private var caption: String {
        switch status {
        case .running: return "Working…"
        case .waiting: return "Waiting for your answer"
        case .failed: return "Stopped on an error"
        case .idle:
            return "\(Self.date(summary.date)) · \(summary.messages) message\(summary.messages == 1 ? "" : "s")"
        }
    }

    @ViewBuilder private var dot: some View {
        switch status {
        case .running: StatusDot(color: UI.ai, pulsing: true)
        case .waiting: StatusDot(color: UI.warning)
        case .failed: StatusDot(color: UI.danger)
        case .idle: StatusDot(color: front ? UI.accent : UI.faint.opacity(0.4), size: 5)
        }
    }
}
