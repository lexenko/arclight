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

    @State private var audioDetails = false

    private var canReviewAudio: Bool {
        chat.kind == .codex && (!chat.running || chat.listeningAccess != nil)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            if audioDetails && canReviewAudio {
                audioReview
            } else {
                SmallCapsLabel("New scenes").padding(.horizontal, 7).padding(.vertical, 4)
                OptionRow(
                    title: "Make it for me", detail: "Build a first draft for you to review.",
                    on: chat.firstCut
                ) {
                    if !chat.firstCut { chat.firstCut = true }
                }
                OptionRow(
                    title: "Step by step", detail: "Pause for your creative decisions.", on: !chat.firstCut
                ) {
                    if chat.firstCut { chat.firstCut = false }
                }
                if !chat.firstCut {
                    Button("Choose when to pause…") {
                        dismiss()
                        ChatSettingsLink.open(.direction)
                    }
                    .buttonStyle(.plain).cursor(.pointingHand).foregroundStyle(UI.focus)
                    .padding(.leading, 26).frame(height: 24)
                }
                if canReviewAudio || chat.canPrepareFirstReply {
                    PopoverMenuDivider()
                }
                if canReviewAudio {
                    PopoverMenuRow(
                        title: "Audio review", symbol: "waveform", trailing: accessLabel, hasSubmenu: true
                    ) { audioDetails = true }
                    .accessibilityValue(accessLabel)
                }
                if chat.canPrepareFirstReply {
                    ThemedCheckbox(
                        "Import images generated in the first reply", isOn: $chat.firstCutPermissions.generatedImages
                    ).padding(.horizontal, 8).padding(.vertical, 6)
                }
            }
        }
        .font(UI.small).foregroundStyle(UI.label2)
        .padding(9).frame(width: 306)
    }

    @ViewBuilder private var audioReview: some View {
        PopoverMenuRow(title: "Audio review", symbol: "chevron.left") { audioDetails = false }
            .accessibilityLabel("Back to Chat options")
        PopoverMenuDivider()
        VStack(alignment: .leading, spacing: 15) {
            Text(
                chat.listeningAccess == nil
                    ? "Codex asks before listening. Clips stay in this chat."
                    : "Clips shared with Codex stay in this chat."
            ).foregroundStyle(UI.text)
            if chat.listeningAccess == .reply || (chat.listeningAccess == nil && chat.canPrepareFirstReply) {
                VStack(alignment: .leading, spacing: 5) {
                    if chat.listeningAccess == nil {
                        Button("First reply only") {
                            chat.firstCutPermissions.audioReview = true
                            dismiss()
                        }.buttonStyle(PillButtonStyle(compact: true))
                    }
                    Text("Up to \(ChatController.listeningLimit) clips from one scene, each up to 15 seconds.")
                }
            }
            if chat.listeningAccess != .reply {
                VStack(alignment: .leading, spacing: 5) {
                    if chat.listeningAccess == nil {
                        Button("Allow for this chat") {
                            chat.firstCutPermissions.audioReview = false
                            chat.preparedAudio = .current(.codex)
                            dismiss()
                        }.buttonStyle(PillButtonStyle(compact: true))
                    }
                    Text(
                        "Up to 15 seconds per clip from any scene or draft across replies. Revoke, stop or disconnect to end access."
                    )
                }
            }
            if chat.listeningAccess != nil {
                Button("Revoke audio access") {
                    chat.revokeChatAudio()
                    audioDetails = false
                }.buttonStyle(PillButtonStyle(compact: true))
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .padding(7)
    }

    private var accessLabel: String {
        switch chat.listeningAccess {
        case .reply: return "One reply"
        case .chat: return "This chat"
        case nil: return "Ask first"
        }
    }
}
