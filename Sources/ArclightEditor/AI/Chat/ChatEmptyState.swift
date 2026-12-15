import ArclightCore
import SwiftUI

struct ChatEmptyState: View {
    let chat: ChatController
    static let examples = [
        "Make a 5-second title card that says “Launch day”.",
        "Make the selected text bigger and slow down its reveal.",
        "Make a YouTube thumbnail for this episode with two A/B variants.",
    ]

    var body: some View {
        VStack(spacing: 18) {
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(UI.raised)
                .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(UI.border, lineWidth: 1))
                .overlay(
                    Image(systemName: "sparkles").font(.system(size: 18, weight: .medium)).foregroundStyle(UI.ai)
                )
                .frame(width: 44, height: 44)
            VStack(spacing: 6) {
                Text("Start a conversation").font(.system(size: 15, weight: .semibold)).foregroundStyle(UI.text)
                Text(
                    chat.hasCredentials
                        ? "Ask for a scene, a thumbnail or a change. Every edit shows live and can be undone in Activity."
                        : "To chat here, add an API key (Anthropic or Vercel AI Gateway) or choose a local CLI below."
                )
                .font(UI.small).foregroundStyle(UI.dim).multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true).frame(maxWidth: 300)
            }
            HarnessMenu(selected: chat.kind)
            if chat.kind == .cli, CLILocator.locate(custom: ChatSettings.cliPath) == nil {
                Label(
                    "Claude CLI wasn't found. Set its path in Settings ▸ AI, or switch connection there.",
                    systemImage: "exclamationmark.triangle.fill"
                )
                .font(UI.small).foregroundStyle(UI.warning).fixedSize(horizontal: false, vertical: true)
            } else if let provider = chat.kind.acp,
                CLILocator.locate(name: provider.command, custom: ChatSettings.acpPath) == nil
            {
                Label(
                    "\(chat.kind.title) wasn't found. Set its path in Settings ▸ AI, or switch connection there.",
                    systemImage: "exclamationmark.triangle.fill"
                )
                .font(UI.small).foregroundStyle(UI.warning).fixedSize(horizontal: false, vertical: true)
            } else if chat.kind == .codex, CLILocator.locateCodex(custom: ChatSettings.codexPath) == nil {
                Label(
                    "Codex CLI wasn't found. Set its path in Settings ▸ AI, or switch connection there.",
                    systemImage: "exclamationmark.triangle.fill"
                )
                .font(UI.small).foregroundStyle(UI.warning).fixedSize(horizontal: false, vertical: true)
            }
            if chat.hasCredentials {
                VStack(spacing: 7) {
                    ForEach(Array(Self.examples.enumerated()), id: \.offset) { i, s in
                        EmptyPromptCard(symbol: Self.icons[i], prompt: s) { chat.insert(s) }
                    }
                }
                .frame(maxWidth: 360)
            } else {
                Button("Open AI settings") { ChatSettingsLink.open() }.buttonStyle(PillButtonStyle(primary: true))
                    .cursor(.pointingHand)
            }
        }
        .padding(20)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    static let icons = ["textformat.size", "slider.horizontal.3", "photo.on.rectangle.angled"]
}

private struct EmptyPromptCard: View {
    let symbol: String
    let prompt: String
    let action: () -> Void
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Image(systemName: symbol).font(.system(size: 12)).foregroundStyle(UI.ai).frame(width: 18)
                Text(prompt).font(UI.small).foregroundStyle(hover ? UI.text : UI.label2).multilineTextAlignment(
                    .leading)
                Spacer(minLength: 0)
                Image(systemName: "arrow.up.left").font(.system(size: 9, weight: .bold))
                    .foregroundStyle(hover ? UI.label2 : UI.faint)
            }
            .padding(.horizontal, 12).padding(.vertical, 10)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous).fill(hover ? UI.hover : UI.raised.opacity(0.75))
            )
            .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(UI.border, lineWidth: 1))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain).cursor(.pointingHand).onHover { hover = $0 }
    }
}
