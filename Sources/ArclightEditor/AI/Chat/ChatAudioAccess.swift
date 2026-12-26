import ArclightCore
import SwiftUI

extension ChatController {
    enum ListeningAccess: Equatable { case reply, chat }

    // The same state drives the grant buttons and the always-visible revoke action.
    var listeningAccess: ListeningAccess? {
        guard kind == .codex else { return nil }
        if audioChatGrant != nil || preparedAudio != nil { return .chat }
        if firstCutPermissions.audioReview || (allowedListening?.remaining ?? 0) > 0 { return .reply }
        return nil
    }

    var canPrepareFirstReply: Bool {
        kind == .codex && firstCut && !running && transcript.items.isEmpty && transcript.turns.isEmpty
            && transcript.cliSession == nil
    }
}

/// Only active permissions take space above the transcript. Do not hide revoke
/// when a reply begins or a different popover is open.
struct ChatAudioAccess: View {
    let chat: ChatController

    var body: some View {
        if let access = chat.listeningAccess {
            grant(access == .chat ? "Audio review · This chat" : "Audio review · One reply", symbol: "waveform") {
                chat.revokeChatAudio()
            }
        }
        if chat.canPrepareFirstReply && chat.firstCutPermissions.generatedImages {
            grant("Image imports · First reply", symbol: "photo") {
                chat.firstCutPermissions.generatedImages = false
            }
        }
    }

    private func grant(_ title: String, symbol: String, revoke: @escaping () -> Void) -> some View {
        HStack(spacing: 6) {
            Label(title, systemImage: symbol).foregroundStyle(UI.ai)
            Spacer(minLength: 0)
            Button("Revoke", action: revoke).buttonStyle(PillButtonStyle(compact: true))
                .accessibilityLabel("Revoke \(title)")
        }
        .font(UI.small.weight(.medium)).padding(.horizontal, 12).padding(.vertical, 5)
        .background(UI.ai.opacity(0.06))
    }
}

/// A grant is explicit and scoped. Opening these controls never changes permission.
struct ChatOptions: View {
    @Bindable var chat: ChatController
    let dismiss: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("New scenes").font(UI.font.weight(.semibold)).foregroundStyle(UI.text)
            AnimatedTabs(options: [true, false], selection: $chat.firstCut, fill: true) {
                $0 ? "Make it for me" : "Step by step"
            }
            Text(
                chat.firstCut
                    ? "Arclight makes creative decisions and builds a playable cut. Some actions still need permission."
                    : "Review creative decisions as you go."
            )
            .fixedSize(horizontal: false, vertical: true)
            if !chat.firstCut {
                Button("Choose when to pause…") {
                    dismiss(); ChatSettingsLink.open(.direction)
                }
                .buttonStyle(.plain).cursor(.pointingHand).foregroundStyle(UI.focus)
            }
            if chat.canPrepareFirstReply {
                ThemedCheckbox(
                    "Import images generated in the first reply", isOn: $chat.firstCutPermissions.generatedImages)
            }
            if chat.kind == .codex, !chat.running || chat.listeningAccess != nil {
                Hairline()
                HStack {
                    Text("Audio review").font(UI.font.weight(.semibold)).foregroundStyle(UI.text)
                    Spacer()
                    Text(accessLabel).foregroundStyle(chat.listeningAccess == nil ? UI.dim : UI.ai)
                }
                if chat.listeningAccess != .reply {
                    Text(
                        "For this chat, Codex can hear up to 15s per clip from any scene or draft across replies. Clips stay in the chat. Access ends on revoke, stop or disconnect."
                    )
                    .fixedSize(horizontal: false, vertical: true)
                }
                if chat.listeningAccess == .reply || (chat.listeningAccess == nil && chat.canPrepareFirstReply) {
                    Text(
                        "One reply allows up to \(ChatController.listeningLimit) clips of up to 15s each from one scene."
                    )
                    .fixedSize(horizontal: false, vertical: true)
                }
                if chat.listeningAccess != nil {
                    Button("Revoke audio access") { chat.revokeChatAudio() }
                        .buttonStyle(PillButtonStyle(compact: true))
                } else {
                    HStack(spacing: 6) {
                        if chat.canPrepareFirstReply {
                            Button("First reply only") {
                                chat.firstCutPermissions.audioReview = true
                                dismiss()
                            }
                        }
                        Button("Allow for this chat") {
                            chat.firstCutPermissions.audioReview = false
                            chat.preparedAudio = .current(.codex)
                            dismiss()
                        }
                    }.buttonStyle(PillButtonStyle(compact: true))
                }
            }
        }
        .font(UI.small).foregroundStyle(UI.label2)
        .popoverChrome(width: 316)
    }

    private var accessLabel: String {
        switch chat.listeningAccess {
        case .reply: return "One reply"
        case .chat: return "This chat"
        case nil: return "Ask first"
        }
    }
}
