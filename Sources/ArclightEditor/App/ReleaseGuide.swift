import AppKit
import ArclightCore
import SwiftUI

enum ReleaseLinks {
    static let github = URL(string: "https://github.com/xndrpr/arclight")!
    static let email = URL(string: "mailto:axndrpr@gmail.com?subject=Arclight%20feedback")!
    static let docs = github.appendingPathComponent("blob/main/docs/install.md")

    static func issue(bug: Bool) -> URL {
        var url = URLComponents(url: github.appendingPathComponent("issues/new"), resolvingAgainstBaseURL: false)!
        url.queryItems = [URLQueryItem(name: "template", value: bug ? "bug_report.yml" : "feature_request.yml")]
        if bug {
            url.queryItems?.append(contentsOf: [
                URLQueryItem(name: "version", value: ArclightVersion.display),
                URLQueryItem(name: "macos", value: ProcessInfo.processInfo.operatingSystemVersionString),
                URLQueryItem(name: "agent", value: ChatSettings.backend.title),
            ])
        }
        return url.url ?? github
    }
}

struct FeedbackButtons: View {
    var body: some View {
        HStack(spacing: 5) {
            Button("GitHub") { NSWorkspace.shared.open(ReleaseLinks.github) }
            Button("Feedback") { NSWorkspace.shared.open(ReleaseLinks.issue(bug: true)) }
            Button("Email") { NSWorkspace.shared.open(ReleaseLinks.email) }
        }.buttonStyle(PillButtonStyle(compact: true)).fixedSize()
    }
}

struct AboutSettings: View {
    @State private var copied = false
    private var report: String {
        let build = Bundle.main.object(forInfoDictionaryKey: "ArclightRevision") as? String ?? "local"
        return [
            "Arclight " + ArclightVersion.display + " (" + build + ")",
            "macOS " + ProcessInfo.processInfo.operatingSystemVersionString,
            "Appearance: " + AppTheme.current.rawValue,
            "AI Chat: " + (Pref.chatEnabled ? ChatSettings.backend.title : "off"),
            "External activity: " + (Pref.agentsEnabled ? "on" : "off"),
            "Script: " + (Pref.scriptEnabled ? "on" : "off"),
        ].joined(separator: "\n")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                LogoMark(height: 22)
                Text("Arclight " + ArclightVersion.display).font(.headline).foregroundStyle(UI.text)
            }
            Text(
                "Create and edit motion graphics on your Mac. Projects stay on disk. When you use chat, your selected provider receives project context, including script excerpts and style notes."
            )
            .font(UI.font).foregroundStyle(UI.label2).fixedSize(horizontal: false, vertical: true)
            HStack {
                Button("Quick Start") { (NSApp.delegate as? AppDelegate)?.showTutorial(nil) }
                Button("What’s new") { (NSApp.delegate as? AppDelegate)?.showNews(nil) }
                Button("Install guide") { NSWorkspace.shared.open(ReleaseLinks.docs) }
            }.buttonStyle(PillButtonStyle())
            Hairline()
            Text("Report a bug or suggest a feature on GitHub, or send private feedback by email.").font(UI.font)
                .foregroundStyle(UI.label2)
            FeedbackButtons()
            Button(copied ? "Copied" : "Copy app details") {
                NSPasteboard.general.copyText(report)
                withMotion(Motion.snappy) { copied = true }
                DispatchQueue.main.asyncAfter(deadline: .now() + 2) { copied = false }
            }.buttonStyle(PillButtonStyle(compact: true)).help(report)
            Text("Includes version, macOS, theme and enabled features. No project files, conversations or keys.").font(
                UI.small
            ).foregroundStyle(UI.dim)
        }.padding(.vertical, 8)
    }
}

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
            "Open AI Chat with ⌥⌘A. Select words in a reply, type a comment and click Add. Collect several before sending. For other apps, connect MCP under External agents."
        ),
        (
            "paintpalette", "Style", "Give your project a look",
            "Open Set style in the toolbar. Describe the mood in a sentence or attach a reference. With chat enabled, Ask AI can propose a style for all scenes."
        ),
        (
            "doc.text", "Script", "Bring in a script",
            "If you use narration, enable Script under Settings → Appearance and choose Script in the toolbar. Paste your narration or import a text or subtitle file. Saving it once makes it available to every chat in the project."
        ),
        (
            "play.rectangle", "Edit", "Make your first cut",
            "Select a layer to change its properties in the inspector. Press Space to play and use the arrow keys to step through frames."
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
                ScrollView {
                    page.frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 22).padding(.vertical, 8)
                }
            }
            Hairline()
            HStack(spacing: 8) {
                if news { FeedbackButtons() } else { Button("Skip", action: close).buttonStyle(PillButtonStyle()) }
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
        if let url = Bundle.main.url(forResource: "CHANGELOG", withExtension: "md"),
            let source = try? String(contentsOf: url, encoding: .utf8),
            let start = source.range(of: "## [\(ArclightVersion.number)]")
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
