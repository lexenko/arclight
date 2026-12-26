import ArclightCore
import SwiftUI

struct ConnectAgentButton: View {
    let projectPath: String?
    var primary = false
    @State private var popover = false

    var body: some View {
        Button(projectPath == nil ? "Connect another…" : "Connect an agent…") { popover.toggle() }
            .buttonStyle(PillButtonStyle(primary: primary, compact: !primary))
            .help("Set up an external agent with MCP")
            .fastPopover(isPresented: $popover, edge: .bottom, align: .leading) {
                VStack(alignment: .leading, spacing: 10) {
                    Text("Connect via MCP").font(UI.font.weight(.semibold)).foregroundStyle(UI.text)
                    ViewThatFits(in: .vertical) {
                        ConnectGuide(projectPath: projectPath).fixedSize(horizontal: false, vertical: true)
                        ScrollView { ConnectGuide(projectPath: projectPath) }.frame(height: 410)
                    }.frame(maxHeight: 410).fixedSize(horizontal: false, vertical: true)
                }.popoverChrome(width: 340)
            }
    }
}

struct AIStatusDot: View {
    let doc: EditorDocument
    @ObservedObject private var monitor = AgentMonitor.shared

    var body: some View {
        SwiftUI.TimelineView(SecondsWhile(on: !monitor.agents.isEmpty)) { ctx in
            let s = AIStatus.compute(for: doc, agents: Pref.agentsEnabled ? monitor.agents : [], now: ctx.date)
            StatusDot(color: s.dotColor, pulsing: s.isBusy, size: 5.5)
                .help(s.text)
        }
    }
}

struct AIStatusText: View {
    let doc: EditorDocument
    @ObservedObject private var monitor = AgentMonitor.shared

    var body: some View {
        SwiftUI.TimelineView(SecondsWhile(on: !monitor.agents.isEmpty)) { ctx in
            let s = AIStatus.compute(for: doc, agents: Pref.agentsEnabled ? monitor.agents : [], now: ctx.date)
            if Pref.agentsEnabled && s.kind != .none {
                Text(s.text).font(UI.small)
                    .foregroundStyle(s.kind == .none ? UI.dim : UI.label2)
                    .lineLimit(1).truncationMode(.tail)
                    .layoutPriority(-1)
            }
        }
    }
}

struct AIPanelMoreMenu: View {
    private enum Page { case menu, notes, style, sound }

    let doc: EditorDocument
    let floating: Bool
    let expanded: Bool
    let collapsed: Bool
    let toggleFloating: () -> Void
    let toggleExpanded: () -> Void
    let toggleCollapsed: () -> Void
    @State private var menuPopover = false
    @State private var page: Page = .menu
    @State private var notesText = ""
    @State private var hasNotes = false
    @State private var activeStyleName: String?

    var body: some View {
        ZStack(alignment: .topTrailing) {
            IconButton(
                symbol: "ellipsis", help: "Pane options, notes, visual style and sound direction", active: menuPopover
            ) {
                hasNotes = ProjectNotes.read(doc.url) != nil
                activeStyleName = StyleLibrary.readProject(doc.url).map {
                    $0.name.isEmpty ? "Active" : $0.name
                }
                page = .menu
                menuPopover.toggle()
            }
            if hasNotes || activeStyleName != nil {
                Circle().fill(UI.accent).frame(width: 4.5, height: 4.5).offset(x: -3, y: 3)
                    .allowsHitTesting(false)
            }
        }
        .onAppear {
            hasNotes = ProjectNotes.read(doc.url) != nil
            activeStyleName = StyleLibrary.readProject(doc.url).map { $0.name.isEmpty ? "Active" : $0.name }
        }
        .fastPopover(isPresented: $menuPopover, edge: .bottom, align: .trailing) {
            Group {
                if page == .notes {
                    ProjectNotesEditor(project: doc.url, text: $notesText, onSave: { hasNotes = $0 }) {
                        menuPopover = false
                    }
                } else if page == .sound {
                    SoundDirectionEditor(doc: doc) { menuPopover = false }
                } else if page == .style {
                    VisualStyleEditor(doc: doc, onSave: { activeStyleName = $0 }) {
                        menuPopover = false
                    }
                } else {
                    VStack(alignment: .leading, spacing: 2) {
                        PopoverMenuRow(
                            title: "Project notes…",
                            symbol: hasNotes ? "note.text" : "note.text.badge.plus",
                            trailing: hasNotes ? "Active" : nil
                        ) {
                            notesText = ProjectNotes.read(doc.url) ?? ""
                            page = .notes
                        }
                        if !doc.isThumbnail {
                            PopoverMenuRow(
                                title: "Sound direction…", symbol: "waveform",
                                trailing: doc.project.audioDirection == nil ? nil : "Active"
                            ) { page = .sound }
                        }
                        PopoverMenuRow(
                            title: "Visual style…",
                            symbol: "paintpalette",
                            trailing: activeStyleName
                        ) {
                            page = .style
                        }
                        PopoverMenuDivider()
                        PopoverMenuRow(
                            title: floating ? "Dock beside inspector" : "Float over editor",
                            symbol: floating ? "sidebar.right" : "rectangle.inset.filled.and.person.filled"
                        ) {
                            menuPopover = false
                            toggleFloating()
                        }
                        if floating {
                            PopoverMenuRow(
                                title: expanded ? "Restore floating size" : "Expand full size",
                                symbol: expanded
                                    ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right"
                            ) {
                                menuPopover = false
                                toggleExpanded()
                            }
                            PopoverMenuRow(
                                title: collapsed ? "Expand panel" : "Collapse to bar",
                                symbol: collapsed ? "chevron.down" : "chevron.up"
                            ) {
                                menuPopover = false
                                toggleCollapsed()
                            }
                        }
                        if Pref.chatEnabled {
                            PopoverMenuRow(
                                title: doc.chat.firstCut ? "Ask me step by step" : "Make it for me",
                                symbol: "film"
                            ) {
                                doc.chat.firstCut.toggle()
                                menuPopover = false
                            }
                            .help("Change who makes creative decisions in this chat. Permissions still apply.")
                            PopoverMenuRow(
                                title: "Open chats window", symbol: "macwindow.on.rectangle", trailing: "⇧⌘A"
                            ) {
                                menuPopover = false
                                doc.openChatWindow()
                            }
                        }
                        PopoverMenuDivider()
                        PopoverMenuRow(title: "AI settings…", symbol: "gearshape") {
                            menuPopover = false
                            ChatSettingsLink.open()
                        }
                    }
                    .padding(6)
                    .frame(width: 224)
                }
            }
            .onDisappear { page = .menu }
        }
    }
}

struct AILauncher: View {
    let doc: EditorDocument
    var compact = false
    @ObservedObject private var monitor = AgentMonitor.shared
    @Preference(Pref.aiPanel) private var presented = false
    private var open: Bool { presented && !doc.moment.isPresented }
    @Preference(Pref.aiFloat) private var layoutRaw = ""
    @Preference(Pref.aiFloating) private var floating = false
    @Preference private var seen: String
    @State private var hover = false

    init(doc: EditorDocument, compact: Bool = false) {
        self.doc = doc
        self.compact = compact
        _seen = Preference(wrappedValue: "", Pref.activitySeen(doc.url))
    }

    var body: some View {
        SwiftUI.TimelineView(SecondsWhile(on: Pref.agentsEnabled && !monitor.agents.isEmpty)) { ctx in
            let status = AIStatus.compute(for: doc, agents: Pref.agentsEnabled ? monitor.agents : [], now: ctx.date)
            let busy = status.isBusy || (Pref.chatEnabled && (doc.existingChats?.runningCount ?? 0) > 0)
            let count = open && !collapsed ? 0 : unseen
            let title = Pref.chatEnabled ? "Chat" : "Activity"
            let shape = RoundedRectangle(cornerRadius: 6, style: .continuous)
            Button {
                withMotion(Motion.snappy) {
                    presented = !open
                    doc.hideMoment()
                }
            } label: {
                HStack(spacing: 7) {
                    Image(
                        systemName: Pref.chatEnabled ? (open ? "bubble.left.fill" : "bubble.left") : "waveform.path.ecg"
                    )
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(open ? UI.focus : UI.label2)
                    if !compact {
                        Text(title).font(UI.small.weight(.medium)).foregroundStyle(open ? UI.focus : UI.text).lineLimit(
                            1)
                    }
                    if count > 0 {
                        Text("\(min(count, 99))").font(UI.monoSmall).foregroundStyle(UI.text)
                            .padding(.horizontal, 4).background(UI.selected, in: RoundedRectangle(cornerRadius: 4))
                    } else if busy || status.kind == .connected {
                        StatusDot(color: busy ? UI.ai : UI.success, pulsing: busy, size: 6)
                    }
                }
                .padding(.horizontal, 9).frame(height: 30)
                .background(open ? UI.focus.opacity(0.15) : hover ? UI.hover : UI.panel, in: shape)
                .overlay(shape.strokeBorder(open ? UI.focus.opacity(0.4) : UI.border))
                .contentShape(shape)
            }
            .buttonStyle(.plain).cursor(.pointingHand).onHover { hover = $0 }
            .accessibilityLabel(title).accessibilityAddTraits(open ? .isSelected : [])
            .help((open ? "Close " : "Open ") + title + " (⌥⌘A)" + (status.kind == .none ? "" : "\n" + status.text))
            .animation(UI.fade, value: hover)
        }
        .background(
            GeometryReader { g in Color.clear.preference(key: AIPillFrameKey.self, value: g.frame(in: .global)) })
    }

    private var collapsed: Bool { floating && (AIPanelLayout.decode(layoutRaw)?.collapsed ?? false) }

    private var unseen: Int {
        guard Pref.agentsEnabled, !seen.isEmpty, doc.activity.contains(where: { $0.id == seen }) else { return 0 }
        return doc.activity.reversed().prefix { $0.id != seen }.filter(\.isAI).count
    }
}
