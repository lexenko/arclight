import AppKit
import ArclightCore
import SwiftUI

struct SettingsView: View {
    let doc: EditorDocument?
    @State private var tab: String
    @State private var detail: AISettingsDetail?

    init(doc: EditorDocument?, initialTab: String? = nil, detail: AISettingsDetail? = nil) {
        _detail = State(initialValue: detail)
        self.doc = doc
        let tabs = Self.tabs(doc)
        _tab = State(
            initialValue: initialTab.flatMap { w in
                tabs.first { $0.lowercased() == w.lowercased() || Self.label($0).lowercased() == w.lowercased() }
            } ?? tabs[0])
    }

    private static func tabs(_ doc: EditorDocument?) -> [String] {
        ["Editor", "AI", "MCP"] + (doc == nil ? [] : ["Project"]) + ["About"]
    }

    var body: some View {
        let tabs = Self.tabs(doc)
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                ForEach(tabs, id: \.self) { t in
                    Button {
                        tab = t
                    } label: {
                        Text(Self.label(t)).font(.system(size: 12.5, weight: .medium))
                            .tabPill(
                                selected: tab == t, padding: 9, height: 28, gap: 2, hitHeight: 40)
                    }
                    .buttonStyle(.plain).cursor(.pointingHand).help(Self.help(t))
                    .accessibilityAddTraits(tab == t ? .isSelected : [])
                }
                Spacer()
            }
            .tabIndicator(for: tab)
            .padding(.horizontal, 14).padding(.top, 30).padding(.bottom, 6)
            .background(WindowDragArea())
            Hairline()
            TabPage(selection: tab) {
                ScrollViewReader { reader in
                    ScrollView {
                        VStack(alignment: .leading, spacing: 10) {
                            if tab != "About" && tab != "AI" && tab != "MCP" {
                                Text(Self.help(tab)).font(UI.font).foregroundStyle(UI.label2).fixedSize(
                                    horizontal: false, vertical: true)
                                Hairline()
                            }
                            switch tab {
                            case "About": AboutSettings()
                            case "Project": if let doc { ProjectSettings(doc: doc) }
                            case "AI": AISettings(detail: $detail)
                            case "MCP": MCPSettings(doc: doc)
                            default: EditorSettings(doc: doc)
                            }
                        }
                        .padding(20)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .onChange(of: detail, initial: true) { _, target in
                        guard tab == "AI", let target else { return }
                        DispatchQueue.main.async { reader.scrollTo(target, anchor: .top) }
                    }
                }
            }
            .clipped()
        }
        .frame(width: 640, height: 560)
        .background(UI.panel)

    }

    private static func label(_ tab: String) -> String {
        switch tab {
        case "Editor": "Appearance"
        case "AI": "Chat & AI"
        case "MCP": "External agents"
        default: tab
        }
    }

    private static func help(_ tab: String) -> String {
        switch tab {
        case "Project": return "Name, canvas size, frame rate, languages and project folder"
        case "AI": return "In-app chat connections, models, and image generation"
        case "MCP": return "Connect external AI agents (Claude Code, Cursor, Codex…) through MCP"
        case "About": return "Version, guides and support"
        default: return "Customize your workspace. These preferences apply to every project."
        }
    }
}

struct SettingRow<C: View>: View {
    let label: String
    var note: String? = nil
    @ViewBuilder let content: C
    var body: some View {
        HStack(alignment: .top, spacing: 16) {
            VStack(alignment: .leading, spacing: 3) {
                Text(label).font(UI.font).foregroundStyle(UI.text)
                if let note {
                    Text(note).font(UI.small).foregroundStyle(UI.dim).fixedSize(horizontal: false, vertical: true)
                }
            }
            .frame(width: 170, alignment: .leading)
            content.frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.vertical, 8)
    }
}
