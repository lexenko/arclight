import AppKit
import ArclightCore
import SwiftUI

enum ReleaseLinks {
    static let support = URL(string: "https://ko-fi.com/ourodax")!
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

struct SupportFooter: View {
    var body: some View {
        HStack(spacing: 8) {
            Button {
                NSWorkspace.shared.open(ReleaseLinks.support)
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "heart.fill").foregroundStyle(UI.accent)
                    Text("Support Arclight on Ko-fi")
                }
                .font(UI.small.weight(.medium)).foregroundStyle(UI.label2).frame(height: 26)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain).cursor(.pointingHand).help("Donate to Arclight development on Ko-fi")
            Spacer(minLength: 0)
            Menu {
                ForEach(CommunityLink.allCases, id: \.self) { link in
                    Button(link.rawValue) { link.open() }
                }
            } label: {
                Image(systemName: "ellipsis").frame(width: 24, height: 24)
            }
            .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
            .accessibilityLabel("GitHub and feedback").help("GitHub and feedback")
        }.frame(maxWidth: 206)
    }
}

private enum CommunityLink: String, CaseIterable {
    case github = "GitHub"
    case bug = "Report a bug"
    case feature = "Request a feature"
    case email = "Email feedback"

    func open() {
        let url: URL =
            switch self {
            case .github: ReleaseLinks.github
            case .bug: ReleaseLinks.issue(bug: true)
            case .feature: ReleaseLinks.issue(bug: false)
            case .email: ReleaseLinks.email
            }
        NSWorkspace.shared.open(url)
    }
}

struct AboutSettings: View {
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
        VStack(alignment: .leading, spacing: 22) {
            HStack(spacing: 12) {
                LogoMark(height: 25)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Arclight").font(.system(size: 18, weight: .semibold)).foregroundStyle(UI.text)
                    HStack(spacing: 3) {
                        Text(ArclightVersion.display).font(UI.small).foregroundStyle(UI.dim)
                        CopyIconButton(help: "Copy app details\n" + report) { NSPasteboard.general.copyText(report) }
                            .accessibilityLabel("Copy app details")
                    }
                }
                Spacer()
                Button("What’s new") { (NSApp.delegate as? AppDelegate)?.showNews(nil) }
                    .buttonStyle(PillButtonStyle(compact: true))
            }
            Hairline()
            HStack(alignment: .top, spacing: 24) {
                VStack(alignment: .leading, spacing: 3) {
                    SmallCapsLabel("Resources").padding(.bottom, 5)
                    action("Quick Start", external: false) { (NSApp.delegate as? AppDelegate)?.showTutorial(nil) }
                    action("Install guide") { NSWorkspace.shared.open(ReleaseLinks.docs) }
                    action(CommunityLink.github.rawValue) { CommunityLink.github.open() }
                }.frame(maxWidth: .infinity, alignment: .leading)
                VStack(alignment: .leading, spacing: 3) {
                    SmallCapsLabel("Feedback").padding(.bottom, 5)
                    ForEach(CommunityLink.allCases.filter { $0 != .github }, id: \.self) { link in
                        action(link.rawValue) { link.open() }
                    }
                }.frame(maxWidth: .infinity, alignment: .leading)
            }
            HStack(spacing: 12) {
                Image(systemName: "heart.fill").foregroundStyle(UI.accent)
                VStack(alignment: .leading, spacing: 3) {
                    Text("Support Arclight").font(UI.font.weight(.semibold)).foregroundStyle(UI.text)
                    Text("Help fund development of this open-source editor.").font(UI.small).foregroundStyle(UI.label2)
                }
                Spacer()
                Button("Donate on Ko-fi") { NSWorkspace.shared.open(ReleaseLinks.support) }
                    .buttonStyle(PillButtonStyle(primary: true))
            }
            .padding(16).background(UI.raised, in: RoundedRectangle(cornerRadius: 8))
            .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(UI.border).allowsHitTesting(false))
            Text(
                "Projects stay on your Mac. When you use chat, your provider receives project context, including script excerpts and style notes."
            )
            .font(UI.small).foregroundStyle(UI.dim).lineSpacing(2).fixedSize(horizontal: false, vertical: true)
        }
        .padding(.vertical, 8)
    }

    private func action(_ title: String, external: Bool = true, perform: @escaping () -> Void) -> some View {
        Button(action: perform) {
            HStack(spacing: 6) {
                Text(title).font(UI.font).foregroundStyle(UI.text)
                Image(systemName: external ? "arrow.up.right" : "arrow.right").font(.system(size: 9)).foregroundStyle(
                    UI.dim)
            }.frame(height: 26).contentShape(Rectangle())
        }.buttonStyle(.plain).cursor(.pointingHand)
    }
}
