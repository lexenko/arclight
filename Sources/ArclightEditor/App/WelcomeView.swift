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
            VStack(alignment: .leading, spacing: 12) {
                Spacer().frame(height: 24)
                HStack(spacing: 8) {
                    LogoMark(height: 20)
                    Text("Arclight").font(.system(size: 22, weight: .semibold)).foregroundStyle(UI.text)
                }
                Button("v\(ArclightVersion.number) · \(ArclightVersion.stage.uppercased())") {
                    (NSApp.delegate as? AppDelegate)?.showNews(nil)
                }
                .font(UI.small).foregroundStyle(UI.dim).buttonStyle(.plain).cursor(.pointingHand)
                .help(ArclightVersion.preview ?? "What’s new")
                Spacer()
                Button(action: new) { Text("New Project").frame(maxWidth: .infinity) }
                    .buttonStyle(PillButtonStyle(primary: true))
                Button(action: open) { Text("Open Project…").frame(maxWidth: .infinity) }
                    .buttonStyle(PillButtonStyle())
                Button {
                    (NSApp.delegate as? AppDelegate)?.showTutorial(nil)
                } label: {
                    Label("Quick Start", systemImage: "book").font(UI.font).foregroundStyle(UI.label2)
                        .frame(maxWidth: .infinity).frame(height: 26).contentShape(Rectangle())
                }.buttonStyle(.plain).cursor(.pointingHand)
                Spacer()
                Hairline()
                SupportFooter()
            }
            .padding(22).frame(width: 250, alignment: .leading)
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
