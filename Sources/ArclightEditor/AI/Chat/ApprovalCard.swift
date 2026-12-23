import ArclightCore
import SwiftUI

struct ApprovalCard: View {
    let chat: ChatController
    let approval: ChatApproval
    let resolved: Bool
    let allowed: Bool

    private var waiting: Bool { !resolved && chat.transcript.pendingApproval?.id == approval.id }

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(spacing: 5) {
                Image(systemName: "lock.shield").font(.system(size: 9.5, weight: .semibold))
                SmallCapsLabel("Permission", color: UI.ai)
                Spacer(minLength: 0)
            }
            .foregroundStyle(UI.ai)
            let images = ChatController.allowImages
            let canAllowImages = approval.options.contains(images)
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(canAllowImages ? "Import generated image?" : approval.tool)
                    .font(.system(size: 11, weight: .medium, design: .monospaced))
                    .foregroundStyle(UI.text)
                if !approval.id.hasPrefix("native-") {
                    Text("wants to run").font(UI.small).foregroundStyle(UI.dim)
                }
            }
            if !approval.detail.isEmpty {
                Text(approval.detail)
                    .font(.system(size: 10.5, design: .monospaced))
                    .foregroundStyle(UI.label2)
                    .lineLimit(6)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(8)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(RoundedRectangle(cornerRadius: 6).fill(UI.field))
            }
            if resolved {
                summary
            } else if waiting {
                if canAllowImages {
                    Text(
                        "You can allow future imports of images generated in this chat until the project closes."
                    )
                    .font(UI.small).foregroundStyle(UI.label2).fixedSize(horizontal: false, vertical: true)
                    Button(images.name) { chat.resolve(approval, option: images) }
                        .buttonStyle(PillButtonStyle(primary: false))
                }
                HStack(spacing: 6) {
                    Spacer()
                    ForEach(approval.options.filter { $0 != images }) { o in
                        if o.allows {
                            Button(o.name) { chat.resolve(approval, option: o) }
                                .buttonStyle(PillButtonStyle(primary: true))
                        } else {
                            Button(o.name) { chat.resolve(approval, option: o) }
                                .buttonStyle(HoverButtonStyle(name: "deny \(o.id)", height: 28))
                        }
                    }
                }
            }
        }
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 10).fill(UI.raised))
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(waiting ? UI.ai.opacity(0.45) : UI.border))
    }

    private var summary: some View {
        let line =
            allowed
            ? (approval.answer == ChatController.allowImages.id
                ? "You allowed generated image imports for this chat." : "You allowed it.")
            : (approval.answer == nil ? "Stopped before it ran." : "You denied it.")
        return HStack(alignment: .top, spacing: 5) {
            Image(systemName: allowed ? "checkmark" : "xmark")
                .font(.system(size: 9, weight: .bold))
                .foregroundStyle(allowed ? UI.success : UI.danger)
                .padding(.top, 2)
            Text(line).font(UI.small).foregroundStyle(UI.label2).fixedSize(horizontal: false, vertical: true)
        }
    }
}
