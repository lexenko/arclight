import AppKit
import ArclightCore
import SwiftUI

struct ChatTextView: NSViewRepresentable {
    @Binding var text: String
    @Binding var height: CGFloat
    @Binding var focused: Bool
    var enabled: Bool
    var visible = true
    var replying = false
    var label = "Chat message"
    var focusRequest = 0
    var submit: () -> Void
    var escape: () -> Bool
    var files: ([URL]) -> Void
    var image: (Data) -> Void

    static let fontSize: CGFloat = 14
    static let inset = NSSize(width: 8, height: 10)
    static let lineHeight: CGFloat = 17
    static var minHeight: CGFloat { lineHeight + inset.height * 2 }
    static var maxHeight: CGFloat { lineHeight * 10 + inset.height * 2 }

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> NSScrollView {
        let scroll = NSScrollView()
        scroll.drawsBackground = false
        scroll.borderType = .noBorder
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.scrollerStyle = .overlay
        let tv = ChatNSTextView()
        tv.autoresizingMask = [.width]
        tv.isVerticallyResizable = true
        tv.isHorizontallyResizable = false
        tv.textContainer?.widthTracksTextView = true
        tv.textContainer?.containerSize = NSSize(width: 0, height: CGFloat.greatestFiniteMagnitude)
        tv.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        tv.font = NSFont.systemFont(ofSize: Self.fontSize)
        tv.setAccessibilityLabel(label)
        tv.setAccessibilityHelp("Return to send. Shift-Return for a new line.")
        tv.isEditable = enabled
        tv.drawsBackground = false
        tv.isRichText = false
        tv.importsGraphics = false
        tv.allowsUndo = true
        tv.isAutomaticQuoteSubstitutionEnabled = false
        tv.isAutomaticDashSubstitutionEnabled = false
        tv.textContainerInset = Self.inset
        tv.string = text
        tv.delegate = context.coordinator
        tv.owner = context.coordinator
        tv.registerForDraggedTypes([.fileURL, .png, .tiff])
        Self.applyTheme(tv)
        context.coordinator.observeTheme(tv)
        scroll.documentView = tv
        tv.postsFrameChangedNotifications = true
        context.coordinator.observeWidth(tv)
        DispatchQueue.main.async {
            let current = context.coordinator.parent
            if current.visible, current.enabled { tv.window?.makeFirstResponder(tv) }
            context.coordinator.measure(tv)
        }
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        let previous = context.coordinator.parent
        let beginReply = replying && !previous.replying
        context.coordinator.parent = self
        guard let tv = scroll.documentView as? ChatNSTextView else { return }
        if previous.label != label { tv.setAccessibilityLabel(label) }
        if tv.isEditable != enabled { tv.isEditable = enabled }
        // Background draft updates (including a queued send) must not steal
        // focus from the timeline, a field in the inspector or a choice.
        if (beginReply || focusRequest != previous.focusRequest) && visible && enabled {
            tv.window?.makeFirstResponder(tv)
        }
        if tv.string != text {
            tv.string = text
            tv.setSelectedRange(NSRange(location: (text as NSString).length, length: 0))
            // SwiftUI can discard a height change made during updateNSView.
            // Measure a restored or queued draft once this update has finished.
            context.coordinator.measureAfterLayout(tv)
        }
        if visible != previous.visible || enabled != previous.enabled {
            DispatchQueue.main.async {
                guard let w = tv.window else { return }
                let current = context.coordinator.parent
                if current.visible && current.enabled {
                    w.makeFirstResponder(tv)
                } else if w.firstResponder === tv {
                    w.makeFirstResponder(nil)
                }
            }
        }
    }

    static func applyTheme(_ tv: NSTextView) {
        let c = NSColor(UI.text)
        if tv.textColor != c { tv.textColor = c }
        if tv.insertionPointColor != c { tv.insertionPointColor = c }
        tv.typingAttributes[.foregroundColor] = c
        tv.typingAttributes[.font] = NSFont.systemFont(ofSize: fontSize)
    }

    final class Coordinator: NSObject, NSTextViewDelegate {
        var parent: ChatTextView
        private var themeToken: NSObjectProtocol?
        init(_ p: ChatTextView) { parent = p }
        private var frameToken: NSObjectProtocol?
        private var lastWidth: CGFloat = 0
        deinit {
            if let t = themeToken { NotificationCenter.default.removeObserver(t) }
            if let t = frameToken { NotificationCenter.default.removeObserver(t) }
        }

        func observeWidth(_ tv: NSTextView) {
            frameToken = NotificationCenter.default.addObserver(
                forName: NSView.frameDidChangeNotification, object: tv, queue: .main
            ) { [weak self, weak tv] _ in
                guard let self, let tv, abs(tv.frame.width - self.lastWidth) > 0.5 else { return }
                self.lastWidth = tv.frame.width
                self.measureAfterLayout(tv)
            }
        }

        func measureAfterLayout(_ tv: NSTextView) {
            DispatchQueue.main.async { [weak self, weak tv] in
                guard let self, let tv else { return }
                self.measure(tv)
            }
        }

        func observeTheme(_ tv: NSTextView) {
            themeToken = NotificationCenter.default.addObserver(forName: .appThemeChanged, object: nil, queue: .main) {
                [weak tv] _ in
                if let tv { ChatTextView.applyTheme(tv) }
            }
        }

        func textDidChange(_ n: Notification) {
            guard let tv = n.object as? NSTextView else { return }
            parent.text = tv.string
            measure(tv)
        }

        func focusChanged(_ on: Bool) { DispatchQueue.main.async { self.parent.focused = on } }

        func measure(_ tv: NSTextView) {
            guard let lm = tv.layoutManager, let tc = tv.textContainer else { return }
            guard tv.frame.width > 40, tc.size.width > 20 else {
                if tv.string.isEmpty, abs(parent.height - ChatTextView.minHeight) > 0.5 {
                    parent.height = ChatTextView.minHeight
                }
                return
            }
            lm.ensureLayout(for: tc)
            let used = lm.usedRect(for: tc).height + tv.textContainerInset.height * 2
            let h = min(max(ceil(used), ChatTextView.minHeight), ChatTextView.maxHeight)
            if abs(h - parent.height) > 0.5 { parent.height = h }
            tv.scrollRangeToVisible(tv.selectedRange())
        }

        func textView(_ tv: NSTextView, doCommandBy sel: Selector) -> Bool {
            switch sel {
            case #selector(NSResponder.insertNewline(_:)):
                let mods = NSApp.currentEvent?.modifierFlags ?? []
                if mods.contains(.shift) || mods.contains(.option) {
                    tv.insertNewlineIgnoringFieldEditor(nil)
                } else if !tv.hasMarkedText() {
                    parent.submit()
                }
                return true
            case #selector(NSResponder.insertLineBreak(_:)),
                #selector(NSResponder.insertNewlineIgnoringFieldEditor(_:)):
                tv.insertNewlineIgnoringFieldEditor(nil)
                return true
            case #selector(NSResponder.cancelOperation(_:)):
                return parent.escape()
            default:
                return false
            }
        }

        func take(_ pb: NSPasteboard) -> Bool {
            let urls =
                (pb.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL]) ?? []
            if !urls.isEmpty {
                parent.files(urls)
                return true
            }
            if let png = Self.png(pb) {
                parent.image(png)
                return true
            }
            return false
        }

        static func png(_ pb: NSPasteboard) -> Data? {
            if let d = pb.data(forType: .png) { return d }
            guard let tiff = pb.data(forType: .tiff), let rep = NSBitmapImageRep(data: tiff) else { return nil }
            return rep.representation(using: .png, properties: [:])
        }
    }
}

final class ChatNSTextView: NSTextView {
    weak var owner: ChatTextView.Coordinator?

    override func becomeFirstResponder() -> Bool {
        let ok = super.becomeFirstResponder()
        if ok { owner?.focusChanged(true) }
        return ok
    }

    override func resignFirstResponder() -> Bool {
        let ok = super.resignFirstResponder()
        if ok { owner?.focusChanged(false) }
        return ok
    }

    override func paste(_ sender: Any?) {
        if owner?.take(.general) == true { return }
        pasteAsPlainText(sender)
    }

    override var readablePasteboardTypes: [NSPasteboard.PasteboardType] {
        [.fileURL, .png, .tiff] + super.readablePasteboardTypes
    }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        Self.hasFiles(sender.draggingPasteboard) ? .copy : super.draggingEntered(sender)
    }

    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation {
        Self.hasFiles(sender.draggingPasteboard) ? .copy : super.draggingUpdated(sender)
    }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        if Self.hasFiles(sender.draggingPasteboard), owner?.take(sender.draggingPasteboard) == true { return true }
        return super.performDragOperation(sender)
    }

    static func hasFiles(_ pb: NSPasteboard) -> Bool {
        pb.canReadObject(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true])
            || pb.data(forType: .png) != nil || pb.data(forType: .tiff) != nil
    }
}
