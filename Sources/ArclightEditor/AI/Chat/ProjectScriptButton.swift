import ArclightCore
import SwiftUI
import UniformTypeIdentifiers

extension Notification.Name {
    static let styleSaved = Notification.Name("ArclightStyleSaved")
}

struct ProjectScriptButton: View {
    let doc: EditorDocument
    var compact = false
    @State private var show = false
    @State private var draft = ""
    @State private var original = ""
    @State private var error = ""

    var body: some View {
        Button {
            original = ProjectScript.read(doc.url) ?? ""
            draft = original
            error = ""
            show = true
        } label: {
            HStack(spacing: 4) {
                Image(systemName: "doc.text")
                if !compact { Text("Script") }
            }.font(UI.small).foregroundStyle(UI.text).padding(.horizontal, 6).frame(height: 24)
        }.buttonStyle(.plain).help("Project script · paste or import text and subtitles")
            .sheet(isPresented: $show) {
                VStack(alignment: .leading, spacing: 12) {
                    Text("Project script").font(.headline)
                    Text("Available in every chat. Use scene IDs as headings to match long scripts to scenes.").font(
                        UI.small)
                    TextEditor(text: $draft).font(.body).padding(6).background(.background)
                    if !error.isEmpty { Text(error).foregroundStyle(UI.danger) }
                    HStack {
                        Button("Import…") {
                            let panel = NSOpenPanel()
                            panel.allowedContentTypes = ProjectScript.extensions.compactMap {
                                UTType(filenameExtension: $0)
                            }
                            guard panel.runModal() == .OK, let url = panel.url else { return }
                            do { draft = try ProjectScript.load(url); error = "" } catch {
                                self.error = "Choose a UTF-8 TXT, MD, SRT or VTT file up to 2 MB."
                            }
                        }
                        Spacer()
                        Button("Cancel") { show = false }.keyboardShortcut(.cancelAction)
                        Button("Save script") {
                            guard original == ProjectScript.read(doc.url) ?? "" else {
                                error = "Script changed in another window. Copy your edits and reopen."; return
                            }
                            do { try ProjectScript.save(draft, project: doc.url); show = false } catch {
                                self.error = "Could not save. Check permissions and the 2 MB limit."
                            }
                        }.keyboardShortcut(.defaultAction)
                    }
                }.padding(20).frame(width: 540, height: 440)
            }
    }
}
