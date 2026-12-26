import AppKit
import ArclightCore
import SwiftUI

struct ChatView: View {
    @State private var notes = NotePresenter()
    let doc: EditorDocument
    let chat: ChatController
    @State private var dropping = false
    @State private var pendingJump = 0
    @State private var composerFocus = 0
    @State private var missingCLI: ChatBackendKind?
    @State private var connectionCheck = 0

    private var canCompose: Bool { chat.hasCredentials && missingCLI != chat.kind }

    private var needsComposer: Bool {
        canCompose || chat.running || !chat.transcript.items.isEmpty || !chat.draft.isEmpty
            || !chat.pending.isEmpty || !chat.annotations.isEmpty || !chat.queue.isEmpty
    }

    private func selectionBar(_ title: String, icon: String, action: @escaping () -> Void) -> some View {
        HStack {
            Label(title, systemImage: icon)
                .lineLimit(1).truncationMode(.middle)
            Spacer()
            if doc.canDirectMoment {
                Button("Direct…") { doc.openMoment() }
                    .buttonStyle(PillButtonStyle(compact: true))
                    .accessibilityLabel("Direct a Moment")
                    .help("Review changes to the selection before applying (⇧R)")
            }
            Button("Add note", action: action).buttonStyle(
                PillButtonStyle(compact: true))
            IconButton(symbol: "xmark", help: "Clear selection") {
                doc.selectedSound = nil
                doc.selection = nil
            }
            .accessibilityLabel("Clear selection")
        }.font(UI.small).foregroundStyle(UI.label2).padding(.horizontal, 14).padding(.vertical, 5)
    }

    @ViewBuilder private var contextBar: some View {
        if doc.soundStudio.active, let range = doc.soundStudio.range {
            HStack(spacing: 8) {
                Label(
                    TransportBar.timecode(range.startSeconds) + " – " + TransportBar.timecode(range.endSeconds),
                    systemImage: "selection.pin.in.out"
                )
                .font(UI.monoSmall).foregroundStyle(UI.label2).lineLimit(1)
                Spacer()
                Button("Direct…") { doc.openMoment() }.buttonStyle(PillButtonStyle(compact: true))
                    .help("Review a Foley change to this passage (⇧R)")
                IconButton(symbol: "xmark", help: "Clear passage") { doc.clearSoundRange() }
            }
            .padding(.horizontal, 14).padding(.vertical, 5)
        } else if let id = doc.selectedSound {
            selectionBar(id == EditorDocument.sceneAudioId ? "Scene audio" : id, icon: "waveform") {
                notes.begin(chat, doc.soundNoteReferences(id))
            }
        } else if !doc.selectedLayerIds.isEmpty {
            selectionBar(doc.selectedLayerIds.sorted().joined(separator: ", "), icon: "scope") {
                notes.begin(chat, doc.layerNoteReferences())
            }
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            ChatAudioAccess(chat: chat)
            ChatProgress(chat: chat).animation(UI.fade, value: chat.transcript.plan == nil && chat.activity == nil)
            if chat.transcript.items.isEmpty {
                ScrollView {
                    ChatEmptyState(doc: doc, chat: chat, missingCLI: missingCLI == chat.kind) { composerFocus += 1 }
                }
                .frame(maxHeight: .infinity, alignment: .top)
            } else {
                ChatMessageList(
                    doc: doc, chat: chat, items: chat.transcript.items, running: chat.running,
                    activity: chat.activity, revision: chat.revision,
                    turns: chat.transcript.turns, pendingScrollToken: pendingJump
                )
                .equatable()
            }
            if let failure = chat.persistence.failure {
                HStack {
                    Label("Chat changes haven’t been saved", systemImage: "exclamationmark.triangle").font(UI.small)
                        .foregroundStyle(UI.warning).help(failure)
                    Spacer()
                    Button("Retry") { chat.persistence.retryAndFlush() }.buttonStyle(PillButtonStyle(compact: true))
                }.padding(8)
            }
            if chat.limitedBackend == chat.kind {
                HStack {
                    Text("Usage limit reached").font(UI.small).foregroundStyle(UI.warning)
                    HarnessMenu(selected: chat.kind)
                }.padding(6)
            }
            contextBar
            ChatPendingBanner(doc: doc, chat: chat) { pendingJump += 1 }
            if needsComposer {
                ChatInput(
                    chat: chat, canCompose: canCompose, sound: doc.soundStudio.active, focusRequest: composerFocus)
            }
        }
        .frame(maxHeight: .infinity, alignment: .top)
        .environment(\.chatProject, chat.project)
        .environment(\.quoteChat, chat)
        .modifier(QuickNoteHost(presenter: notes))
        .task(id: chat.transcript.turns.last?.finished) {
            await chat.loadCodexMetrics()
        }
        .onChange(of: chat.pendingItemID) { _, _ in chat.replyingToChoice = false }
        .onDrop(of: [.fileURL, .image], isTargeted: $dropping) { providers in
            guard canCompose else { return false }
            DropReader.load(providers, includeImages: true) { urls, images in
                chat.attach(files: urls)
                for d in images { chat.attach(image: d) }
            }
            return true
        }
        .overlay {
            if dropping {
                RoundedRectangle(cornerRadius: 8).stroke(UI.accent, style: StrokeStyle(lineWidth: 1.5, dash: [5, 4]))
                    .background(RoundedRectangle(cornerRadius: 8).fill(UI.accent.opacity(0.06)))
                    .overlay(
                        Label("Drop to attach", systemImage: "paperclip").font(UI.small).foregroundStyle(UI.accent)
                    )
                    .padding(4).allowsHitTesting(false)
            }
        }
        .task(id: connectionCheck) { await checkConnection() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            if missingCLI != nil { connectionCheck += 1 }
        }
        .onReceive(NotificationCenter.default.publisher(for: .chatSettingsChanged)) { _ in
            chat.settingsChanged()
            connectionCheck += 1
        }
    }

    @MainActor private func checkConnection() async {
        let kind = chat.kind
        guard let (_, command, path) = ChatSettings.cliChecks.first(where: { $0.0 == kind }) else {
            missingCLI = nil
            return
        }
        let found = await Task.detached { CLILocator.locate(name: command, custom: path) != nil }.value
        if !Task.isCancelled && chat.kind == kind { missingCLI = found ? nil : kind }
    }
}
