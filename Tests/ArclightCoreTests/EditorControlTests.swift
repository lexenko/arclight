import AppKit
import SwiftUI
import Testing

@testable import ArclightEditor

@MainActor @Suite(.serialized) struct EditorControlTests {
    @Test func sliderDrawAndInputShareEndpointsAndSteps() {
        let scale = SliderScale(range: -60...12, step: 0.5)
        for value in stride(from: -60.0, through: 12.0, by: 0.5) {
            let x = scale.x(for: value, width: 137)
            #expect(scale.value(at: x, width: 137) == value)
        }
        #expect(scale.value(at: -80, width: 137) == -60)
        #expect(scale.value(at: 170, width: 137) == 12)
        #expect(scale.value(at: 0, width: 0) == -60)
        #expect(scale.snap(0.74) == 0.5)
        #expect(scale.snap(0.76) == 1)
        let partial = SliderScale(range: 0...0.43, step: 0.1)
        #expect(partial.snap(0.5) == 0.43)
        #expect(partial.value(at: 100, width: 100) == 0.43)
        let fixed = SliderScale(range: 0...0)
        #expect(fixed.value(at: fixed.x(for: 0, width: 60), width: 60) == 0)
    }

    @Test func sliderTracksTheWholeRailAndEndsEachDragOnce() throws {
        _ = NSApplication.shared
        let window = Offscreen.window(NSSize(width: 112, height: 22))
        defer { window.close() }
        var level = 0.503
        var edits: [Bool] = []
        let control = ThemedSlider(
            value: Binding(get: { level }, set: { level = $0 }), in: 0...1, step: 0.01,
            onEditingChanged: { edits.append($0) }
        )
        let host = Offscreen.host(control, in: window)
        window.orderFrontRegardless()
        Offscreen.pump(0.1) { host.layoutSubtreeIfNeeded() }

        let input = try #require(descendant(SliderInputView.self, of: host))
        #expect(input.bounds.size == host.bounds.size)
        #expect(
            input.trackingAreas.contains {
                $0.owner === input && $0.options.contains([.cursorUpdate, .inVisibleRect, .mouseEnteredAndExited])
            })
        let update = try #require(
            NSEvent.enterExitEvent(
                with: .cursorUpdate, location: NSPoint(x: 5, y: 11), modifierFlags: [], timestamp: 0,
                windowNumber: window.windowNumber, context: nil, eventNumber: 0, trackingNumber: 0, userData: nil))
        NSCursor.arrow.push()
        defer { NSCursor.pop() }
        input.cursorUpdate(with: update)
        #expect(NSCursor.current == .resizeLeftRight)

        let mouse = SyntheticMouse(window)
        func send(_ type: NSEvent.EventType, _ x: CGFloat) {
            mouse.send(type, NSPoint(x: x, y: 11), after: 0.02, clickCount: 1)
        }
        send(.leftMouseDown, 59)
        send(.leftMouseUp, 59)
        #expect(level == 0.503 && edits.isEmpty)
        send(.leftMouseDown, 59)
        send(.leftMouseDragged, 69)
        #expect(level == 0.6)
        send(.leftMouseDragged, 89)
        send(.leftMouseUp, 89)
        #expect(level == 0.8 && edits == [true, false])
        send(.leftMouseDown, 6)
        send(.leftMouseUp, 6)
        #expect(level == 0 && edits == [true, false, true, false])

        let right = try #require(
            NSEvent.keyEvent(
                with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber,
                context: nil, characters: "\u{f703}", charactersIgnoringModifiers: "\u{f703}", isARepeat: false,
                keyCode: 124))
        window.sendEvent(right)
        #expect(level == 0.01 && edits.count == 4)
    }

    @Test func assistantContinuationLeavesRoomForCopyWithoutRewrappingWhenStreamingEnds() throws {
        _ = NSApplication.shared
        let size = NSSize(width: 300, height: 320)
        let window = Offscreen.window(size)
        defer { window.close() }
        func row(live: Bool, header: Bool = false) -> some View {
            ChatAssistantRow(text: String(repeating: "A word or two. ", count: 18), live: live, showsAuthor: header)
                .frame(width: size.width, height: size.height, alignment: .topLeading)
        }
        let host = NSHostingView(rootView: row(live: true))
        window.contentView = host
        window.orderFrontRegardless()
        func textFrame() throws -> NSRect {
            host.layoutSubtreeIfNeeded()
            let text = try #require(descendant(CommentTextView.self, of: host))
            return text.convert(text.bounds, to: host)
        }

        let streaming = try textFrame()
        host.rootView = row(live: false)
        let finished = try textFrame()
        #expect(finished == streaming)
        #expect(finished.width > 0)
        let copyWidth = NSHostingView(rootView: CopyIconButton(help: "Copy message") {}).fittingSize.width
        #expect(size.width - finished.maxX >= copyWidth)

        host.rootView = row(live: false, header: true)
        let withHeader = try textFrame()
        #expect(withHeader.width > finished.width)
    }

    @Test func replacingDraftGrowsThenShrinksTheComposerWithoutClippingText() async throws {
        _ = NSApplication.shared
        let window = Offscreen.window(NSSize(width: 300, height: 260))
        defer { window.close() }
        let host = NSHostingView(rootView: Draft(text: "One line"))
        window.contentView = host
        window.orderFrontRegardless()
        func layout() async {
            host.layoutSubtreeIfNeeded()
            await withCheckedContinuation { continuation in
                DispatchQueue.main.async { continuation.resume() }
            }
            host.layoutSubtreeIfNeeded()
        }
        await layout()
        let editor = try #require(descendant(ChatNSTextView.self, of: host))
        let scroll = try #require(editor.enclosingScrollView)

        for lines in [3, 14, 2, 1] {
            host.rootView = Draft(text: Array(repeating: "One line", count: lines).joined(separator: "\n"))
            await layout()
            let visible = scroll.documentVisibleRect
            #expect(abs(visible.height - min(editor.frame.height, ChatTextView.maxHeight)) < 1)
            #expect(abs(visible.maxY - editor.frame.height) < 1)
            if lines < 10 { #expect(visible.minY == 0) }
            #expect(window.firstResponder !== editor)
        }
    }

    private struct Draft: View {
        let text: String
        @State private var height = ChatTextView.minHeight
        var body: some View {
            ChatTextView(
                text: .constant(text), height: $height, focused: .constant(false), enabled: true, visible: false,
                submit: {}, escape: { false }, files: { _ in }, image: { _ in }
            ).frame(width: 300, height: height)
                .frame(width: 300, height: 260, alignment: .bottom)
        }
    }

    private func descendant<V: NSView>(_ type: V.Type, of root: NSView) -> V? {
        if let view = root as? V { return view }
        for child in root.subviews {
            if let view = descendant(type, of: child) { return view }
        }
        return nil
    }
}
