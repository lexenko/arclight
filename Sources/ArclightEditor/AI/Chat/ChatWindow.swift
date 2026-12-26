import AppKit
import ArclightCore
import SwiftUI

final class ChatWindowController: NSWindowController, NSWindowDelegate {
    init(doc: EditorDocument) {
        let w = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 980, height: 760),
            styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView], backing: .buffered,
            defer: false)
        w.minSize = NSSize(width: 520, height: 380)
        w.title = "Chats — \(doc.project.name)"
        super.init(window: w)
        w.delegate = self
        AppWindows.configure(w, background: .panel, content: ChatWindowView(doc: doc, chats: doc.chats).themedRoot())
        w.titleVisibility = .visible
        w.setFrameAutosaveName("arclight.chats")
        if !w.setFrameUsingName("arclight.chats") { w.center() }
    }

    required init?(coder: NSCoder) { fatalError() }
}

extension EditorDocument {
    func openChatWindow() {
        guard Pref.chatEnabled else { return }
        if chatWindow == nil { chatWindow = ChatWindowController(doc: self) }
        chatWindow?.showWindow(nil)
        chatWindow?.window?.makeKeyAndOrderFront(nil)
    }
}

struct ChatWindowView: View {
    let doc: EditorDocument
    let chats: ChatStore

    var body: some View {
        GeometryReader { g in
            let sidebar = g.size.width >= 680
            HStack(spacing: 0) {
                if sidebar {
                    ChatSidebar(chats: chats).frame(width: 250)
                        .transition(.move(edge: .leading).combined(with: .opacity))
                    Rectangle().fill(UI.border).frame(width: 1)
                }
                VStack(spacing: 0) {
                    HStack(spacing: 6) {
                        ChatThreadButton(doc: doc, chats: chats)
                        Spacer(minLength: 4)
                        ChatConnectionButton(chat: chats.active)
                        ChatUsageButton(chat: chats.active, chats: chats)
                        if !chats.active.transcript.items.isEmpty {
                            IconButton(symbol: "square.and.pencil", help: "New chat (⌘N)") { chats.newChat() }
                                .accessibilityLabel("New chat")
                        }
                        ProjectNotesButton(project: chats.project)
                        IconButton(symbol: "gearshape", help: "AI settings") { ChatSettingsLink.open() }
                    }
                    .padding(.leading, 8).padding(.trailing, 6)
                    .frame(height: AIPanelLayout.headerHeight)
                    .background(UI.panel)
                    Hairline()
                    ChatView(doc: doc, chat: chats.active).id(chats.activeID)
                }
                .transition(.opacity)
            }
            .animation(Motion.snappy, value: sidebar)
            .animation(Motion.animation(UI.fade), value: chats.activeID)
        }
        .background(UI.panel)
    }
}

struct ChatSidebar: View {
    let chats: ChatStore
    @State private var renaming: String?
    @State private var name = ""
    @FocusState private var nameFocused: Bool

    var body: some View {
        VStack(spacing: 0) {
            Button {
                chats.newChat()
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "square.and.pencil").font(.system(size: 11, weight: .medium))
                    Text("New chat").font(UI.font)
                    Spacer()
                    Text("⌘N").font(UI.monoSmall).foregroundStyle(UI.faint)
                }
                .foregroundStyle(UI.text).padding(.horizontal, 10).frame(height: 30)
                .background(RoundedRectangle(cornerRadius: 7).fill(UI.raised))
                .overlay(RoundedRectangle(cornerRadius: 7).stroke(UI.border))
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain).cursor(.pointingHand).keyboardShortcut("n", modifiers: .command)
            .padding(10)
            ScrollView {
                LazyVStack(spacing: 2) {
                    ForEach(Array(chats.list.enumerated()), id: \.element.id) { i, c in
                        row(c, shortcut: i < 9 ? i + 1 : nil)
                    }
                }
                .padding(.horizontal, 6).padding(.bottom, 8)
                .animation(Motion.snappy, value: chats.list.map(\.id))
            }
        }
        .background(UI.bg)
    }

    @ViewBuilder private func row(_ c: ChatTranscript.Summary, shortcut: Int?) -> some View {
        let front = c.id == chats.activeID
        let status = chats.status(c.id)
        ChatThreadRow(
            summary: c, front: front, status: status, renaming: renaming == c.id, name: $name,
            nameFocused: $nameFocused, titleLines: 2,
            openRow: { chats.select(c.id) },
            commitRename: {
                chats.rename(c.id, to: name)
                renaming = nil
            }
        )
        .contextMenu {
            Button("Rename") {
                name = c.title; renaming = c.id
                DispatchQueue.main.async { nameFocused = true }
            }
            Button("Delete", role: .destructive) { chats.delete(c.id) }
        }
        .background {
            if let shortcut {
                Button("") { chats.select(c.id) }
                    .keyboardShortcut(KeyEquivalent(Character("\(shortcut)")), modifiers: .command)
                    .opacity(0).allowsHitTesting(false)
            }
        }
    }
}
