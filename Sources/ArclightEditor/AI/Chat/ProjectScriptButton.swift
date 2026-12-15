import AppKit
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

    var body: some View {
        Button {
            show = true
        } label: {
            HStack(spacing: 5) {
                Image(systemName: "doc.text")
                if !compact { Text("Script") }
            }
        }.buttonStyle(PillButtonStyle(compact: true)).help("Project script · paste or import text and subtitles")
            .sheet(isPresented: $show) {
                ProjectScriptEditor(project: doc.url, scenes: doc.scenes) { show = false }.themedRoot()
            }
    }
}

struct ProjectScriptEditor: View {
    let project: URL
    let scenes: [ArclightCore.Scene]
    @State private var showScenes = false
    @State private var insertion = 0
    let close: () -> Void
    @State private var draft = ""
    @State private var original = ""
    @State private var error = ""
    @State private var source = ""
    @FocusState private var focused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label("Project script", systemImage: "doc.text").font(.system(size: 16, weight: .semibold))
                Spacer()
                Button(action: importFile) { Label("Import file…", systemImage: "square.and.arrow.down") }
                    .buttonStyle(PillButtonStyle())
            }
            Text(
                "Paste narration or import subtitles. To link a section to a scene, put the cursor before it and insert a heading."
            )
            .font(UI.font).foregroundStyle(UI.label2).fixedSize(horizontal: false, vertical: true)
            VStack(alignment: .leading, spacing: 0) {
                TextEditor(text: $draft).font(.system(size: 13)).lineSpacing(4)
                    .scrollContentBackground(.hidden).focused($focused).tint(UI.accent)
                    .overlay(alignment: .topLeading) {
                        if draft.isEmpty {
                            Text("Write or paste your script here…").font(.system(size: 13))
                                .foregroundStyle(UI.dim).padding(.leading, 5).allowsHitTesting(false)
                        }
                    }.padding(12)
                Hairline()
                HStack {
                    Text(source.isEmpty ? "TXT   MD   SRT   VTT   ·   UTF-8, up to 2 MB" : source)
                        .lineLimit(1).truncationMode(.middle)
                    Spacer()
                    Text("\(draft.count.formatted()) characters")
                }.font(UI.small).foregroundStyle(UI.dim).padding(10).background(UI.raised)
            }.background(UI.field).clipShape(RoundedRectangle(cornerRadius: 8))
                .overlay(
                    RoundedRectangle(cornerRadius: 8).strokeBorder(focused ? UI.accent.opacity(0.65) : UI.fieldBorder))
            if !error.isEmpty { Text(error).font(UI.small).foregroundStyle(UI.danger) }
            HStack {
                if !scenes.isEmpty {
                    Button {
                        let editor = NSApp.keyWindow?.firstResponder as? NSTextView
                        insertion =
                            editor?.string == draft
                            ? editor?.selectedRange().location ?? draft.utf16.count : draft.utf16.count
                        showScenes.toggle()
                    } label: {
                        Label("Insert scene heading", systemImage: "text.badge.plus")
                    }.buttonStyle(PillButtonStyle()).fastPopover(isPresented: $showScenes, edge: .top) {
                        ScrollView {
                            LazyVStack(spacing: 2) {
                                ForEach(Array(scenes.enumerated()), id: \.element.id) { index, scene in
                                    PopoverMenuRow(title: "\(index+1). " + (scene.name ?? scene.id), symbol: "film") {
                                        let at = String.Index(utf16Offset: min(insertion, draft.utf16.count), in: draft)
                                        let prefix = at == draft.startIndex || draft[..<at].hasSuffix("\n") ? "" : "\n"
                                        draft.insert(contentsOf: prefix + ProjectScript.heading(scene) + "\n", at: at)
                                        showScenes = false
                                        focused = true
                                    }
                                }
                            }.padding(6)
                        }.frame(width: 280, height: min(260, CGFloat(scenes.count) * 36 + 12))
                    }
                }
                Spacer()
                Button("Cancel", action: close).buttonStyle(PillButtonStyle()).keyboardShortcut(.cancelAction)
                Button("Save script", action: save).buttonStyle(PillButtonStyle(primary: true))
                    .keyboardShortcut("s").disabled(draft == original)
            }
        }.foregroundStyle(UI.text).padding(20).frame(width: 580, height: 444).background(UI.panel)
            .onAppear {
                original = ProjectScript.read(project) ?? ""; draft = original; focused = true
            }
    }

    private func importFile() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = ProjectScript.extensions.compactMap { UTType(filenameExtension: $0) }
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            draft = try ProjectScript.load(url)
            source = url.lastPathComponent
            error = ""
        } catch { self.error = "Choose a UTF-8 TXT, MD, SRT or VTT file up to 2 MB." }
    }

    private func save() {
        guard original == ProjectScript.read(project) ?? "" else {
            error = "The script changed elsewhere. Copy your edits and reopen it."
            return
        }
        do { try ProjectScript.save(draft, project: project); close() } catch {
            self.error = "Could not save. Check permissions and the 2 MB limit."
        }
    }
}
