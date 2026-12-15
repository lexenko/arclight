import AppKit
import ArclightCore
import SwiftUI

enum AlphaLinks {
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

struct AlphaGuide: View {
    let news: Bool
    let close: () -> Void
    @State private var index = 0
    @State private var selected = ChatSettings.backend
    private let pages = [
        (
            "bubble.left.and.bubble.right", "Connect an AI",
            "Choose a CLI you’ve signed in to, or add a key in AI Settings. Detected means the CLI is installed. You can switch connections from the model menu during a chat."
        ),
        (
            "paintpalette", "Set the visual style",
            "Open a project and choose Set style in the toolbar. Pick a starting look or add a reference image. Every chat uses these choices. Expand Colors & Fonts to adjust shared scene colors and type."
        ),
        (
            "doc.text", "Bring in your script",
            "Open Script to paste text or import a TXT, MD, SRT or VTT file. Use scene IDs as headings. Save once to share the script with future chats in this project."
        ),
        (
            "play.rectangle", "Direct the first cut",
            "Try “Make a five-second opening using the first line of my script.” Press Space to play. Select a layer and pin it to your next message. Use All properties for timing and effects."
        ),
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Text("ARCLIGHT   /   \(ArclightVersion.number) ALPHA").font(UI.monoSmall).foregroundStyle(UI.accent)
                Spacer()
                if !news { Text("\(index + 1) of \(pages.count)").font(UI.small).foregroundStyle(UI.dim) }
            }
            if news {
                Text("What’s new").font(.title2.bold())
                ScrollView {
                    Text(changelog).font(UI.font).textSelection(.enabled).frame(
                        maxWidth: .infinity, alignment: .leading)
                }
            } else {
                Label(pages[index].1, systemImage: pages[index].0).font(.title2.bold())
                Text(pages[index].2).font(UI.font).fixedSize(horizontal: false, vertical: true)
                if index == 0 {
                    HStack {
                        HarnessMenu(selected: selected)
                        Button("AI Settings…") { (NSApp.delegate as? AppDelegate)?.showSettings(tab: "AI") }
                    }
                }
            }
            Spacer(minLength: 0)
            HStack {
                Link("GitHub", destination: AlphaLinks.github)
                Link("Feedback", destination: AlphaLinks.issue(bug: true))
                Link("Email", destination: AlphaLinks.email)
                Spacer()
                if !news && index > 0 { Button("Back") { index -= 1 } }
                if !news && index < pages.count - 1 {
                    Button("Skip", action: close)
                    Button("Next") { index += 1 }.keyboardShortcut(.defaultAction)
                } else {
                    Button("Done", action: close).keyboardShortcut(.defaultAction)
                }
            }.font(UI.small)
        }.foregroundStyle(UI.text).padding(24).frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(UI.panel)
            .onReceive(NotificationCenter.default.publisher(for: .chatSettingsChanged)) { _ in
                selected = ChatSettings.backend
            }
    }

    private var changelog: String {
        if let url = Bundle.main.url(forResource: "CHANGELOG", withExtension: "md"),
            let source = try? String(contentsOf: url, encoding: .utf8),
            let start = source.range(of: "## [\(ArclightVersion.number)]")
        {
            return String(source[start.lowerBound...]).replacingOccurrences(of: "### ", with: "").replacingOccurrences(
                of: "## ", with: "")
        }
        return
            "Visual Style and Script travel with your project. Pin layers to chat, switch AI connections and explore the simplified inspector."
    }
}
