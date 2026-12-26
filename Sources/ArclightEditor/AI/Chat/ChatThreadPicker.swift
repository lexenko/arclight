import ArclightCore
import SwiftUI

struct ChatThreadButton: View {
    let doc: EditorDocument
    let chats: ChatStore
    @State private var popover = false
    @State private var filter = ""
    @State private var renaming: String?
    @State private var name = ""
    @FocusState private var nameFocused: Bool

    private var title: String {
        chats.list.first { $0.id == chats.activeID }?.title ?? "New chat"
    }

    private var filtered: [ChatTranscript.Summary] {
        let q = filter.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !q.isEmpty else { return chats.list }
        return chats.list.filter { $0.title.lowercased().contains(q) }
    }

    var body: some View {
        HeaderChip(active: popover, action: { popover.toggle() }) {
            HStack(spacing: 4) {
                Text(title).font(UI.font.weight(.semibold)).lineLimit(1).truncationMode(.tail)
                Image(systemName: "chevron.down").font(.system(size: 7, weight: .bold)).foregroundStyle(UI.dim)
                if chats.runningCount > (chats.status(chats.activeID) == .running ? 1 : 0) {
                    Circle().fill(UI.ai).frame(width: 5.5, height: 5.5).help("Another chat is working")
                }
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .frame(minWidth: 48, maxWidth: .infinity, alignment: .leading)
        .accessibilityLabel("Switch chat").accessibilityValue(title)
        .help("Threads (\(chats.list.count)) · ⌘K")
        .onReceive(NotificationCenter.default.publisher(for: .toggleChatSwitcher)) { n in
            if (n.object as? EditorDocument) === doc { popover.toggle() }
        }
        .fastPopover(isPresented: $popover, edge: .bottom, align: .leading) {
            popoverContent
                .popoverChrome(width: 320)
                .onDisappear {
                    filter = ""
                    renaming = nil
                }
        }
    }

    private var popoverContent: some View {
        let rows = Array(filtered.prefix(40))
        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                SmallCapsLabel("Threads")
                Spacer()
                Button {
                    chats.newChat()
                    popover = false
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "plus").font(.system(size: 9, weight: .bold))
                        Text("New chat").font(UI.small)
                        Text("⌘N").font(.system(size: 9.5, design: .monospaced)).foregroundStyle(UI.faint)
                    }
                }
                .buttonStyle(HoverButtonStyle(name: "new chat", height: 22))
            }
            if chats.list.count > 5 {
                ThemedTextField(placeholder: "Filter threads…", text: $filter)
            }
            ScrollView {
                LazyVStack(spacing: 2) {
                    ForEach(rows) { c in
                        ChatThreadRow(
                            summary: c,
                            front: c.id == chats.activeID,
                            status: chats.status(c.id),
                            renaming: renaming == c.id,
                            name: $name,
                            nameFocused: $nameFocused,
                            openRow: {
                                chats.select(c.id)
                                popover = false
                            },
                            startRename: {
                                name = c.title
                                renaming = c.id
                                DispatchQueue.main.async { nameFocused = true }
                            },
                            commitRename: {
                                chats.rename(c.id, to: name)
                                renaming = nil
                            },
                            deleteRow: { chats.delete(c.id) }
                        )
                    }
                    if rows.isEmpty {
                        Text("No matching threads.").font(UI.small).foregroundStyle(UI.dim).padding(.vertical, 12)
                    }
                }
            }
            .frame(height: min(max(44, CGFloat(rows.count) * 46), 310))
        }
    }
}
