import SwiftUI

extension Workspace {
    func createItem(in doc: EditorDocument) {
        switch self {
        case .motion: doc.newScene()
        case .thumbnail: doc.newThumbnail()
        }
    }

    var creationTemplate: TemplateGallery.Mode {
        switch self {
        case .motion: .newScene
        case .thumbnail: .newArtboard
        }
    }
}

/// The sidebar owns its destination even when the document switches workspaces
/// while a popover is open. Keyboard commands use the currently active workspace.
struct WorkspaceCreationMenu: View {
    let doc: EditorDocument
    let workspace: Workspace
    @State private var popover = false
    @State private var hover = false

    private var scene: Bool { workspace == .motion }

    var body: some View {
        Button {
            popover.toggle()
        } label: {
            Image(systemName: "plus").font(.system(size: 11, weight: .medium))
                .foregroundStyle(hover || popover ? UI.text : UI.dim)
                .frame(width: 24, height: 22)
                .background(RoundedRectangle(cornerRadius: 5).fill(hover || popover ? UI.hover : .clear))
                .hitArea()
        }
        .buttonStyle(.plain).fixedSize().onHover { hover = $0 }
        .accessibilityLabel(scene ? "New scene" : "New thumbnail page")
        .help(
            scene
                ? "New scene (⇧⌘N) or from a template (⌥⌘N)"
                : "New thumbnail page (⇧⌘N) or one from a thumbnail template"
        )
        .cursor(.pointingHand)
        .fastPopover(isPresented: $popover, edge: .bottom, align: .trailing) {
            VStack(alignment: .leading, spacing: 2) {
                PopoverMenuRow(title: scene ? "New Scene" : "New Thumbnail Page", symbol: "plus", trailing: "⇧⌘N") {
                    popover = false
                    workspace.createItem(in: doc)
                }
                PopoverMenuRow(
                    title: scene ? "New Scene from Template…" : "New from Template…",
                    symbol: "square.stack.3d.up", trailing: scene ? "⌥⌘N" : nil
                ) {
                    popover = false
                    LibrarySheets.templates(doc, mode: workspace.creationTemplate)
                }
            }
            .padding(6)
            .frame(width: scene ? 225 : 215)
        }
    }
}
