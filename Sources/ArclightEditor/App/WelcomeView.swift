import AppKit
import ArclightCore
import SwiftUI

struct WelcomeView: View {
    let open: () -> Void
    let new: () -> Void
    let openURL: (URL) -> Void
    @State private var hover: URL?
    @State private var recents = Recents.all

    var body: some View {
        HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 16) {
                Spacer().frame(height: 24)
                HStack(spacing: 8) {
                    LogoMark(height: 20)
                    Text("Arclight").font(.system(size: 22, weight: .semibold)).foregroundStyle(UI.text)
                }
                Button("v\(ArclightVersion.number) · ALPHA") { (NSApp.delegate as? AppDelegate)?.showNews(nil) }
                    .buttonStyle(.plain).font(UI.monoSmall).foregroundStyle(UI.accent)
                    .padding(.horizontal, 8).padding(.vertical, 4).background(UI.raised, in: Capsule()).help(
                        "What’s new")
                Text("Motion graphics, built with AI.").font(UI.font).foregroundStyle(UI.dim)
                Spacer()
                Button("New Project", action: new).buttonStyle(PillButtonStyle(primary: true))
                Button("Open…", action: open).buttonStyle(PillButtonStyle())
                Button("Quick Start Tutorial") { (NSApp.delegate as? AppDelegate)?.showTutorial(nil) }
                    .buttonStyle(.plain).font(UI.small).foregroundStyle(UI.accent)
                HStack {
                    Link("GitHub", destination: AlphaLinks.github)
                    Link("Feedback", destination: AlphaLinks.issue(bug: true))
                    Link("Email", destination: AlphaLinks.email)
                }.font(UI.small)
            }
            .padding(28).frame(width: 240, alignment: .leading)
            Hairline(vertical: true)
            VStack(alignment: .leading, spacing: 0) {
                SectionHeader(title: "Recent").padding(.top, 20)
                if recents.isEmpty {
                    Text("No recent projects").font(UI.font).foregroundStyle(UI.faint).padding(12)
                }
                ScrollView {
                    ForEach(recents, id: \.self) { u in
                        Button {
                            openURL(u)
                        } label: {
                            HStack(spacing: 10) {
                                ProjectThumb(url: u).frame(width: 64, height: 36)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(Recents.name(u)).font(UI.font).foregroundStyle(UI.text)
                                    Text(u.deletingLastPathComponent().tildePath)
                                        .font(UI.monoSmall).foregroundStyle(UI.dim).lineLimit(1).truncationMode(.middle)
                                }
                            }
                            .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 12).padding(
                                .vertical, 6
                            )
                            .background(hover == u ? UI.hover : .clear).contentShape(Rectangle())
                        }
                        .buttonStyle(.plain).onHover { h in hover = h ? u : nil }.cursor(.pointingHand)
                        .contextMenu {
                            Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([u]) }
                            Button("Remove from Recent") {
                                Recents.remove(u); recents = Recents.all
                            }
                        }
                    }
                }
            }
            .frame(maxWidth: .infinity)
        }
        .background(WindowDragArea())
        .background(UI.bg)
        .frame(width: 620, height: 420)
    }
}
