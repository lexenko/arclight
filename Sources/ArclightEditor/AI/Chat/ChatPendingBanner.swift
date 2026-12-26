import ArclightCore
import SwiftUI

/// A pending choice takes priority over approval, then review. Keep the
/// action visible while the transcript scrolls independently behind it.
struct ChatPendingBanner: View {
    let doc: EditorDocument
    let chat: ChatController
    let show: () -> Void

    var body: some View {
        if let choice = chat.transcript.pendingChoice {
            VStack(alignment: .leading, spacing: 4) {
                ChoiceBanner(
                    choice: choice, replying: chat.replyingToChoice,
                    toggle: { chat.replyingToChoice.toggle() }, show: show,
                    canReply: chat.hasCredentials
                )
                if chat.replyingToChoice {
                    let count = chat.frameNotes.notes(for: choice).count
                    if count > 0 {
                        Text(count == 1 ? "Includes 1 frame comment" : "Includes \(count) frame comments")
                            .font(UI.small).foregroundStyle(UI.label2)
                    }
                }
            }
            .pendingBannerStyle()
        } else if let approval = chat.transcript.pendingApproval {
            HStack(spacing: 7) {
                Image(systemName: "lock.shield").font(.system(size: 10)).foregroundStyle(UI.warning)
                Text("Approval needed").font(UI.small.weight(.medium)).foregroundStyle(UI.label2)
                Text(approval.tool).font(.system(size: 10.5, design: .monospaced)).foregroundStyle(UI.dim)
                    .lineLimit(1).truncationMode(.tail)
                Spacer(minLength: 4)
                Button("Show", action: show).buttonStyle(PillButtonStyle(compact: true))
                    .help("Scroll to the approval")
            }
            .pendingBannerStyle()
        } else if !chat.running, let hold = chat.transcript.pendingReview {
            ReviewBanner(doc: doc, chat: chat, hold: hold)
                .pendingBannerStyle()
        }
    }
}

private extension View {
    func pendingBannerStyle() -> some View {
        padding(.horizontal, 12).padding(.vertical, 6)
            .background(UI.raised.opacity(0.6))
            .overlay(alignment: .bottom) { Hairline() }
    }
}

private struct ChatBannerLayout<Status: View, Actions: View>: View {
    let status: Status
    let actions: Actions
    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 8) {
                status.fixedSize()
                Spacer(minLength: 0)
                actions.fixedSize()
            }
            VStack(alignment: .leading, spacing: 6) {
                status
                actions
            }.frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

private struct ReviewBanner: View {
    let doc: EditorDocument
    let chat: ChatController
    let hold: ReviewHold
    @StateObject private var frames = ChoiceFrames()
    @State private var viewing = false

    var body: some View {
        ChatBannerLayout(status: status, actions: actions)
            .sheet(isPresented: $viewing, onDismiss: { frames.cancelAll() }) {
                if let draft = hold.draft {
                    ChoiceViewer(
                        doc: doc, chat: chat, frames: frames, choice: preview(draft),
                        picked: .constant([]), comment: .constant(""), waiting: false,
                        index: 0, toggle: { _ in }, confirm: {})
                }
            }
    }

    private func preview(_ card: ChatChoice) -> ChatChoice {
        var draft = card
        draft.question = "Draft · " + hold.title
        return draft
    }

    private var status: some View {
        Label(hold.title, systemImage: "exclamationmark.circle")
            .font(UI.small.weight(.medium)).foregroundStyle(UI.warning)
    }

    private var actions: some View {
        HStack(spacing: 6) {
            if hold.draft != nil {
                Button("View draft") { viewing = true }.buttonStyle(PillButtonStyle(compact: true))
                    .help("Inspect the current draft without approving it")
            }
            if chat.kind == .codex && ChatSettings.independentReview {
                Button(hold.needsRevision ? "Revise" : "Retry review") {
                    guard !chat.running, chat.transcript.pendingReview == hold else { return }
                    chat.post(hold.retryRequest, files: [])
                }.buttonStyle(PillButtonStyle(primary: true, compact: true))
                    .disabled(!Pref.chatEnabled || !chat.hasCredentials)
                    .help("Send a new request to the agent. Uses your model allowance.")
            } else {
                Button("Review settings") { ChatSettingsLink.open(.reviews) }
                    .buttonStyle(PillButtonStyle(compact: true))
                    .help("Enable independent art review with Codex to retry")
            }
            Button {
                chat.transcript.dismissReview()
                chat.revision += 1
                chat.persist()
            } label: {
                Image(systemName: "xmark")
            }
            .buttonStyle(.plain).cursor(.pointingHand).help("Dismiss without approving the draft")
        }
    }
}

struct ChoiceBanner: View {
    let choice: ChatChoice
    let replying: Bool
    let toggle: () -> Void
    let show: () -> Void
    var canReply = true

    var body: some View {
        ChatBannerLayout(status: status, actions: actions)
    }

    private var status: some View {
        HStack(spacing: 6) {
            Image(systemName: replying ? "arrowshape.turn.up.left.fill" : ChoiceCard.symbol(choice.stage))
                .font(.system(size: 11)).foregroundStyle(UI.ai)
            Text(choice.stage.label + (replying ? " reply" : " ready"))
                .font(UI.small.weight(.medium)).foregroundStyle(UI.text)
        }
        .help(choice.question)
    }

    private var actions: some View {
        HStack(spacing: 6) {
            if canReply || replying {
                Button(replying ? "Cancel reply" : "Reply in chat", action: toggle)
                    .buttonStyle(PillButtonStyle(primary: replying, compact: true))
                    .help(
                        replying ? "Send your next message separately" : "Use your next message to answer this choice")
            }
            Button("Show", action: show).buttonStyle(PillButtonStyle(compact: true))
                .accessibilityLabel("Show " + choice.stage.label.lowercased())
                .help("Scroll to the choice")
        }
    }
}
