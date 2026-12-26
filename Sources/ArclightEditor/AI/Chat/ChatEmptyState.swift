import ArclightCore
import SwiftUI

struct ChatEmptyState: View {
    let doc: EditorDocument
    let chat: ChatController
    let missingCLI: Bool
    let focusComposer: () -> Void
    @Preference(Pref.thumbnails) private var thumbnails = false

    private var title: String {
        if doc.soundStudio.active { return "What should it sound like?" }
        return doc.isThumbnail ? "What should stand out?" : "What would you like to make?"
    }

    private var examples: [(String, String)] {
        if doc.soundStudio.active {
            return [
                ("waveform", "Balance the sound in this scene. Keep the picture locked."),
                ("cursorarrow.click", "Add subtle sound effects to the main actions."),
            ]
        }
        let cover = ("photo.on.rectangle.angled", "Make a YouTube thumbnail for this episode with two A/B variants.")
        if doc.isThumbnail {
            return [cover, ("textformat.size", "Make the headline easier to read on a phone.")]
        }
        var prompts = [
            ("play.rectangle", "Make a 5-second opener. Time the reveal of “Launch day” to an original sound."),
            ("textformat.size", "Make the selected text bigger and slow down its reveal."),
        ]
        if thumbnails { prompts.append(cover) }
        return prompts
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            if !chat.hasCredentials || missingCLI {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Set up Chat").font(.system(size: 17, weight: .semibold)).foregroundStyle(UI.text)
                    Text(
                        missingCLI
                            ? "Arclight couldn’t find \(chat.kind.title). Check its path in settings or choose another provider."
                            : "Choose a provider to start editing this project in Chat."
                    )
                    .font(UI.font).foregroundStyle(UI.label2)
                    .fixedSize(horizontal: false, vertical: true)
                }
                HStack {
                    Text("Provider").font(UI.small).foregroundStyle(UI.label2)
                    Spacer(minLength: 6)
                    HarnessMenu(selected: chat.kind)
                }
                Button("Open Chat settings…") { ChatSettingsLink.open() }
                    .buttonStyle(PillButtonStyle(primary: true))
            } else if chat.annotations.isEmpty && chat.pending.isEmpty {
                Text(title).font(.system(size: 17, weight: .semibold)).foregroundStyle(UI.text)
                    .fixedSize(horizontal: false, vertical: true)
                VStack(spacing: 2) {
                    ForEach(examples, id: \.1) { symbol, prompt in
                        ChatSuggestion(symbol: symbol, prompt: prompt) {
                            chat.insert(prompt)
                            focusComposer()
                        }
                    }
                }
            }
        }
        .frame(maxWidth: 380, alignment: .leading)
        .padding(.horizontal, 20).padding(.vertical, 28)
        .frame(maxWidth: .infinity, alignment: .top)
    }
}

private struct ChatSuggestion: View {
    let symbol: String
    let prompt: String
    let action: () -> Void
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Image(systemName: symbol).font(UI.small).foregroundStyle(UI.ai).frame(width: 16)
                Text(prompt).font(UI.font).foregroundStyle(hover ? UI.text : UI.label2)
                    .fixedSize(horizontal: false, vertical: true).multilineTextAlignment(.leading)
                Spacer(minLength: 0)
                Image(systemName: "arrow.up.left").font(.system(size: 9, weight: .medium))
                    .foregroundStyle(hover ? UI.label2 : UI.dim)
            }
            .padding(.horizontal, 7).padding(.vertical, 10)
            .background(hover ? UI.hover : .clear, in: RoundedRectangle(cornerRadius: 7))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain).cursor(.pointingHand).onHover { hover = $0 }
        .help("Insert this request in the message box").accessibilityHint("Inserts a draft for you to review")
    }
}
