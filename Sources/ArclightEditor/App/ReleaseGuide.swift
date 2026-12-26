import AppKit
import ArclightCore
import SwiftUI

struct ReleaseGuide: View {
    static let width: CGFloat = 560
    static let height: CGFloat = 480
    let news: Bool
    let close: () -> Void
    @State private var index: Int
    @State private var selected = ChatSettings.backend

    private static let pages = [
        (
            "rectangle.3.group", "Workspace", "What do you want to make?",
            "Edit and export without AI. Pick any extras now or later in Settings → Appearance."
        ),
        (
            "bubble.left.and.bubble.right", "Chat", "Working with AI is optional",
            "Open Chat with ⌥⌘A. Click a suggestion to start a draft. Choose Options beside Send to set when the agent pauses. To connect another app, choose Activity → Connect an agent."
        ),
        (
            "paintpalette", "Style", "Give your project a look",
            "In Motion, click the empty canvas to deselect layers. In the inspector, choose Direction → Visual style. Describe the mood or attach a reference."
        ),
        (
            "doc.text", "Script", "Bring in a script",
            "Enable Script in Settings → Appearance. Open the … menu in the top bar and choose Project script. Paste narration or import subtitles. Saved scripts are available to every chat in the project."
        ),
        (
            "play.rectangle", "Edit", "Make your first cut",
            "Select a layer to edit it. Press Space to play or use the arrow keys to step through frames. In Sound, click a note or hit count to edit individual events."
        ),
    ]

    init(news: Bool, close: @escaping () -> Void, step: Int = 0) {
        self.news = news
        self.close = close
        _index = State(initialValue: min(max(0, step), Self.pages.count - 1))
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                LogoMark(height: 18)
                Text(news ? "What’s new" : "Quick Start").font(.system(size: 15, weight: .semibold))
                Spacer()
                Text(ArclightVersion.display).font(UI.monoSmall).foregroundStyle(UI.dim)
            }.padding(.horizontal, 22).frame(height: 48).background(WindowDragArea())
            Hairline()
            if news {
                ScrollView {
                    Text(changelog).font(UI.font).textSelection(.enabled).frame(
                        maxWidth: .infinity, alignment: .leading
                    ).padding(22)
                }
            } else {
                AnimatedTabs(options: Array(Self.pages.indices), selection: $index) { n in
                    "\(n + 1)  " + Self.pages[n].1
                }.frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 22).padding(.vertical, 13)
                TabPage(selection: index) {
                    ScrollView {
                        page.frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 22).padding(
                            .vertical, 8)
                    }
                }
            }
            Hairline()
            HStack(spacing: 8) {
                if news { SupportFooter() } else { Button("Skip", action: close).buttonStyle(PillButtonStyle()) }
                Spacer()
                if !news && index > 0 { Button("Back") { index -= 1 }.buttonStyle(PillButtonStyle()) }
                Button(news || index == Self.pages.count - 1 ? "Done" : "Next") {
                    if news || index == Self.pages.count - 1 { close() } else { index += 1 }
                }.buttonStyle(PillButtonStyle(primary: true)).keyboardShortcut(.defaultAction)
            }.padding(.horizontal, 22).frame(height: 58)
        }.foregroundStyle(UI.text).padding(.top, 24)
            .frame(width: Self.width, height: Self.height).background(UI.panel).ignoresSafeArea()
            .onReceive(NotificationCenter.default.publisher(for: .chatSettingsChanged)) { _ in
                selected = ChatSettings.backend
            }
    }

    private var page: some View {
        let item = Self.pages[index]
        return VStack(alignment: .leading, spacing: 13) {
            Label(item.2, systemImage: item.0).font(.system(size: 19, weight: .semibold))
            Text(item.3).font(UI.font).lineSpacing(3).foregroundStyle(UI.label2).fixedSize(
                horizontal: false, vertical: true)
            switch index {
            case 0:
                WorkspaceOptions()
            case 1:
                if Pref.chatEnabled { HarnessMenu(selected: selected) }
                HStack {
                    Button("Chat settings…") { (NSApp.delegate as? AppDelegate)?.showSettings(tab: "AI") }
                    Button("External agents…") { (NSApp.delegate as? AppDelegate)?.showSettings(tab: "MCP") }
                }.buttonStyle(PillButtonStyle(compact: true))
            default:
                Text(
                    [
                        "", "", "“Try ink on warm paper with slow, layered motion.”",
                        "Supported files   ·   TXT   MD   SRT   VTT",
                        "Drag the end marker on the timeline to change the length of the scene.",
                    ][index]
                )
                .font(UI.font).foregroundStyle(UI.text).padding(12).background(
                    UI.raised, in: RoundedRectangle(cornerRadius: 7))
            }
        }
    }

    private var changelog: String {
        let sectionName = ArclightVersion.preview == nil ? ArclightVersion.release : "Unreleased"
        if let url = Bundle.main.url(forResource: "CHANGELOG", withExtension: "md"),
            let source = try? String(contentsOf: url, encoding: .utf8),
            let start = source.range(of: "## [\(sectionName)]")
        {
            let section = source[start.lowerBound...]
            let end = section.range(of: "\n## [")?.lowerBound ?? section.endIndex
            return String(section[..<end]).replacingOccurrences(of: "### ", with: "").replacingOccurrences(
                of: "## ", with: "")
        }
        return
            "Visual Style and Script travel with your project. Pin layers to chat, switch AI connections and explore the simplified inspector."
    }
}
