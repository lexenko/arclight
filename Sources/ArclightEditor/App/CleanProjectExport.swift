import AppKit
import ArclightCore

extension EditorWindowController {
    @objc func exportCleanProject(_ sender: Any?) {
        guard doc.saveNow().succeeded else { return }
        let source = doc.url
        let picker = NSOpenPanel()
        picker.canChooseDirectories = true
        picker.canChooseFiles = false
        picker.canCreateDirectories = true
        picker.prompt = "Review Files"
        picker.message = "Choose a folder for a separate, shareable project."
        guard picker.runModal() == .OK, let folder = picker.url else { return }
        let base = source.deletingPathExtension().lastPathComponent
        let dest = folder.appendingPathComponent(base + " Clean.arclight")
        Task { @MainActor in
            do {
                let plan = try await Task.detached { try CleanProject(project: source) }.value
                let review = NSAlert()
                review.messageText = "Share \(plan.files.count) files in \(dest.lastPathComponent)?"
                review.informativeText = """
                    Excludes chats, logs, history, drafts, private notes and editor state. Review the list below. Media can contain metadata. Check that you can share the included fonts and symbols.
                    """
                let scroll = NSScrollView(frame: NSRect(x: 0, y: 0, width: 400, height: 180))
                scroll.hasVerticalScroller = true
                let list = NSTextView(frame: scroll.bounds)
                list.isEditable = false
                list.isVerticallyResizable = true
                list.textContainer?.widthTracksTextView = true
                list.font = .monospacedSystemFont(ofSize: 11, weight: .regular)
                list.string = plan.files.joined(separator: "\n")
                scroll.documentView = list
                review.accessoryView = scroll
                review.addButton(withTitle: "Export Copy")
                review.addButton(withTitle: "Cancel")
                guard review.runModal() == .alertFirstButtonReturn else { return }
                try await Task.detached { try plan.write(to: dest) }.value
                NSWorkspace.shared.activateFileViewerSelecting([dest])
            } catch {
                let alert = NSAlert()
                alert.messageText = "Couldn’t export a clean project"
                alert.informativeText = String(describing: error)
                alert.runModal()
            }
        }
    }
}
