import ArclightCore
import SwiftUI

/// Consent is kept in memory by the controller. This view never restores it from a project.
struct ChatAudioAccess: View {
    let chat: ChatController
    var introductory = false
    @State private var open = false

    private var acrossReplies: Bool { chat.audioChatGrant != nil || chat.preparedAudio != nil }
    private var thisReply: Bool {
        chat.firstCutPermissions.audioReview || (chat.allowedListening?.remaining ?? 0) > 0
    }

    private var label: String {
        if acrossReplies { return "Audio review · This chat" }
        if thisReply { return "Audio review · One reply" }
        return "Audio review"
    }

    var body: some View {
        if chat.kind == .codex && (acrossReplies || thisReply || !chat.running) {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 6) {
                    Label(label, systemImage: acrossReplies || thisReply ? "checkmark.circle.fill" : "waveform")
                        .foregroundStyle(acrossReplies || thisReply ? UI.ai : UI.label2)
                    Spacer(minLength: 0)
                    if acrossReplies || thisReply {
                        Button("Revoke") { chat.revokeChatAudio() }
                            .buttonStyle(PillButtonStyle(compact: true))
                    } else if !introductory {
                        Button("Allow for this chat…") { open = true }
                            .buttonStyle(PillButtonStyle(compact: true))
                            .fastPopover(isPresented: $open, edge: .bottom, align: .center) {
                                VStack(alignment: .leading, spacing: 10) {
                                    Text("Audio review in Codex").font(UI.font.weight(.semibold))
                                    explanation
                                    HStack {
                                        Button("Cancel") { open = false }
                                        Spacer()
                                        grantButton
                                    }
                                }.padding(12).frame(width: 272)
                            }
                    } else {
                        Text("Ask first").foregroundStyle(UI.dim)
                    }
                }.font(UI.small.weight(.medium))
                if introductory {
                    if thisReply {
                        Text(
                            "Codex can review up to \(ChatController.listeningLimit) clips of up to 15s from one scene in the first reply."
                        )
                        .font(UI.small).foregroundStyle(UI.label2).fixedSize(horizontal: false, vertical: true)
                    } else {
                        explanation
                    }
                    if !acrossReplies && !thisReply {
                        HStack(spacing: 6) {
                            grantButton
                            if chat.firstCut {
                                Button("First reply only") { chat.firstCutPermissions.audioReview = true }
                                    .buttonStyle(PillButtonStyle(compact: true))
                                    .help(
                                        "Allow up to \(ChatController.listeningLimit) excerpts from one scene during the first reply."
                                    )
                            }
                        }
                        if chat.firstCut {
                            Text("First reply only covers up to \(ChatController.listeningLimit) clips from one scene.")
                                .font(UI.small).foregroundStyle(UI.dim).fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
            }
            .padding(.horizontal, introductory ? 0 : 12).padding(.vertical, introductory ? 0 : 5)
        }
    }

    private var explanation: some View {
        Text(
            "Let Codex hear up to 15s per clip from any scene or draft in this project across replies. Clips stay in the chat. Access ends on revoke, stop or disconnect."
        )
        .font(UI.small).foregroundStyle(UI.label2).fixedSize(horizontal: false, vertical: true)
    }

    private var grantButton: some View {
        Button("Allow for this chat") {
            chat.firstCutPermissions.audioReview = false
            chat.preparedAudio = .current(.codex)
            open = false
        }.buttonStyle(PillButtonStyle(compact: true))
    }
}
