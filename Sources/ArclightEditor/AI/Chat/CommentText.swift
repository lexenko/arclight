import AppKit
import Carbon.HIToolbox
import SwiftUI

/// Read-only TextKit view. AppKit tracks a mouse selection inside mouseDown,
/// so report the final range once, after tracking has finished.
final class CommentTextView: NSTextView {
    var comment: ((String, CGPoint) -> Void)?
    private var laidOutWidth: CGFloat?

    func displayText(_ value: NSAttributedString) {
        guard let storage = textStorage, !storage.isEqual(to: value) else { return }
        storage.setAttributedString(value)
        laidOutWidth = nil
        needsLayout = true
        invalidateIntrinsicContentSize()
    }

    override func layout() {
        super.layout()
        // SwiftUI sizes the bubble for the whole string. TextKit can estimate the
        // skipped paragraphs after a scroll jump, leaving a blank tail.
        guard bounds.width > 0, bounds.width != laidOutWidth, let manager = textLayoutManager else { return }
        laidOutWidth = bounds.width
        manager.ensureLayout(for: manager.documentRange)
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    // A non-Latin input source can report "с" for the Copy key. Handle the
    // selection before the editor clears focus or dispatches a layer command.
    func handleSelectionKey(_ event: NSEvent, pasteboard: NSPasteboard = .general) -> Bool {
        guard event.modifierFlags.intersection([.command, .option, .control, .shift]) == .command else { return false }
        let key = (event.characters ?? event.charactersIgnoringModifiers ?? "").lowercased()
        let useKeyCode = key.first?.isASCII == false
        if key == "a" || (useKeyCode && event.keyCode == kVK_ANSI_A) {
            selectAll(nil)
            return true
        }
        guard key == "c" || (useKeyCode && event.keyCode == kVK_ANSI_C), selectedRange().length > 0 else {
            return false
        }
        return writeSelection(to: pasteboard, types: writablePasteboardTypes)
    }

    override func mouseDown(with event: NSEvent) {
        super.mouseDown(with: event)
        offerComment()
    }

    func offerComment() {
        let range = selectedRange()
        guard range.length > 0, range.location != NSNotFound, let comment else { return }
        let excerpt = (string as NSString).substring(with: range)
        guard !excerpt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        let end = (string as NSString).rangeOfComposedCharacterSequence(at: NSMaxRange(range) - 1).location
        let rect = firstRect(forCharacterRange: NSRange(location: end, length: 1), actualRange: nil)
        let point = rect.isEmpty ? NSEvent.mouseLocation : CGPoint(x: rect.midX, y: rect.minY)
        comment(excerpt, point)
    }
}

struct CommentText: NSViewRepresentable {
    let value: NSAttributedString
    var wraps = true
    @Environment(\.notePresenter) private var presenter
    @Environment(\.quoteChat) private var chat

    func makeNSView(context: Context) -> CommentTextView {
        let view = CommentTextView(frame: .zero)
        view.isEditable = false
        view.isSelectable = true
        view.drawsBackground = false
        view.textContainerInset = .zero
        view.textContainer?.lineFragmentPadding = 0
        view.textContainer?.widthTracksTextView = true
        view.isVerticallyResizable = false
        view.isHorizontallyResizable = false
        return view
    }

    func updateNSView(_ view: CommentTextView, context: Context) {
        view.displayText(value)
        view.linkTextAttributes = [
            .foregroundColor: NSColor(UI.accent), .underlineStyle: NSUnderlineStyle.single.rawValue,
        ]
        guard chat != nil else { view.comment = nil; return }
        view.comment = { [weak presenter, weak chat, weak view] text, point in
            guard let chat else { return }
            let original = view?.selectedRange()
            presenter?.quote(chat, text, at: point) {
                guard let view, view.selectedRange() == original else { return }
                view.setSelectedRange(NSRange(location: 0, length: 0))
            }
        }
    }

    func sizeThatFits(_ proposal: ProposedViewSize, nsView: CommentTextView, context: Context) -> CGSize? {
        let width = wraps ? proposal.width ?? 100000 : 100000
        let rect = value.boundingRect(
            with: NSSize(width: max(1, width), height: .greatestFiniteMagnitude),
            options: [.usesLineFragmentOrigin, .usesFontLeading])
        return CGSize(width: min(width, ceil(rect.width)), height: ceil(rect.height) + 1)
    }
}

extension CommentText {
    static var paragraph: NSParagraphStyle {
        let style = NSMutableParagraphStyle()
        style.lineSpacing = 3.5
        return style
    }

    static func plain(_ text: String, code: Bool = false) -> NSAttributedString {
        NSAttributedString(
            string: text,
            attributes: [
                .font: code ? NSFont.monospacedSystemFont(ofSize: 11, weight: .regular) : NSFont.systemFont(ofSize: 13),
                .foregroundColor: NSColor(code ? UI.label2 : UI.text),
                .paragraphStyle: code ? NSParagraphStyle.default : paragraph,
            ])
    }
}
