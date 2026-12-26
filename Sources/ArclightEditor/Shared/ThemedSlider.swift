import AppKit
import SwiftUI

/// The thumb's centre travels between two inset endpoints. Keep the same
/// geometry for drawing, grabbing anywhere on the rail and dragging a thumb.
struct SliderScale {
    let range: ClosedRange<Double>
    var step: Double?
    static let inset: CGFloat = 6

    func x(for value: Double, width: CGFloat) -> CGFloat {
        let span = range.upperBound - range.lowerBound
        let progress = span > 0 ? (clamp(value) - range.lowerBound) / span : 0
        return min(width / 2, Self.inset) + progress * max(0, width - 2 * Self.inset)
    }

    func value(at x: CGFloat, width: CGFloat) -> Double {
        let span = width - 2 * Self.inset
        guard span > 0 else { return range.lowerBound }
        let progress = (x - Self.inset) / span
        if progress <= 0 { return range.lowerBound }
        if progress >= 1 { return range.upperBound }
        return snap(range.lowerBound + progress * (range.upperBound - range.lowerBound))
    }

    func snap(_ value: Double) -> Double {
        guard value > range.lowerBound, value < range.upperBound, let step, step > 0 else { return clamp(value) }
        return clamp(range.lowerBound + ((value - range.lowerBound) / step).rounded() * step)
    }

    func clamp(_ value: Double) -> Double { min(range.upperBound, max(range.lowerBound, value)) }
}

/// One control for inspector values, monitoring and mix levels. The binding
/// can preview during a drag and record one undo step when editing ends.
struct ThemedSlider: View {
    private let value: Binding<Double>
    private let scale: SliderScale
    private let tint: Color?
    private let onEditingChanged: (Bool) -> Void
    @Environment(\.isEnabled) private var enabled
    @State private var highlighted = false
    @State private var dragValue: Double?

    init<Value: BinaryFloatingPoint>(
        value: Binding<Value>, in range: ClosedRange<Value>, step: Double? = nil,
        tint: Color? = nil, onEditingChanged: @escaping (Bool) -> Void = { _ in }
    ) {
        self.value = Binding(get: { Double(value.wrappedValue) }, set: { value.wrappedValue = Value($0) })
        scale = SliderScale(range: Double(range.lowerBound)...Double(range.upperBound), step: step)
        self.tint = tint
        self.onEditingChanged = onEditingChanged
    }

    var body: some View {
        let active = enabled && (highlighted || dragValue != nil)
        let color = tint ?? UI.focus
        GeometryReader { g in
            let width = g.size.width
            let x = scale.x(for: value.wrappedValue, width: width)
            let inset = SliderScale.inset
            ZStack(alignment: .leading) {
                Capsule().fill(UI.label2.opacity(0.22))
                    .frame(width: max(0, width - 2 * inset), height: 3).offset(x: inset)
                Capsule().fill(color.opacity(active ? 1 : 0.8))
                    .frame(width: max(0, x - inset), height: 3).offset(x: inset)
                Circle().fill(UI.text).frame(width: 11, height: 11)
                    .overlay(Circle().strokeBorder(UI.panel.opacity(0.5), lineWidth: 0.5))
                    .background(Circle().fill(color.opacity(active ? 0.22 : 0)).frame(width: 19, height: 19))
                    .position(x: x, y: g.size.height / 2)
            }
            .frame(width: width, height: g.size.height, alignment: .leading)
            .overlay {
                SliderInput(
                    enabled: enabled, thumb: x, highlight: { highlighted = $0 }, adjust: adjust,
                    move: { location in
                        let next = scale.value(at: location, width: width)
                        // Multiple drag events can arrive before SwiftUI refreshes a draft binding.
                        guard next != (dragValue ?? value.wrappedValue) else { return }
                        if dragValue == nil { onEditingChanged(true) }
                        dragValue = next
                        value.wrappedValue = next
                    }, release: finish
                )
            }
        }
        .frame(minWidth: 32, maxWidth: .infinity).frame(height: 22)
        .opacity(enabled ? 1 : 0.45)
        .accessibilityRepresentation {
            Slider(value: value, in: scale.range)
                .accessibilityAdjustableAction { adjust($0 == .increment ? 1 : -1) }
        }
        .onChange(of: enabled) { _, on in if !on { finish() } }
        .onDisappear { finish() }
    }

    private func adjust(_ direction: Double) {
        guard enabled else { return }
        let step = scale.step ?? (scale.range.upperBound - scale.range.lowerBound) / 100
        let next = scale.snap(value.wrappedValue + direction * step)
        if next != value.wrappedValue { value.wrappedValue = next }
    }

    private func finish() {
        guard dragValue != nil else { return }
        dragValue = nil
        onEditingChanged(false)
    }
}

/// The whole rail, including the ends of the thumb, is one AppKit tracking
/// area. AppKit restores the cursor on exit, even if a popover closes mid-drag.
private struct SliderInput: NSViewRepresentable {
    let enabled: Bool
    let thumb: CGFloat
    let highlight: (Bool) -> Void
    let adjust: (Double) -> Void
    let move: (CGFloat) -> Void
    let release: () -> Void

    func makeNSView(context: Context) -> SliderInputView {
        let view = SliderInputView()
        view.addTrackingArea(
            NSTrackingArea(
                rect: .zero, options: [.inVisibleRect, .mouseEnteredAndExited, .cursorUpdate, .activeInActiveApp],
                owner: view, userInfo: nil
            ))
        return view
    }

    func updateNSView(_ view: SliderInputView, context: Context) {
        view.input = self
    }

    static func dismantleNSView(_ view: SliderInputView, coordinator: ()) { view.input = nil }
}

final class SliderInputView: NSView {
    fileprivate var input: SliderInput?
    private var grabOffset: CGFloat?
    private var inside = false
    private var focused = false
    override var acceptsFirstResponder: Bool { input?.enabled == true }
    override var mouseDownCanMoveWindow: Bool { false }

    override func cursorUpdate(with event: NSEvent) {
        (acceptsFirstResponder ? NSCursor.resizeLeftRight : .arrow).set()
    }

    override func mouseEntered(with event: NSEvent) {
        inside = true
        input?.highlight(true)
    }

    override func mouseExited(with event: NSEvent) {
        inside = false
        input?.highlight(focused)
    }

    override func becomeFirstResponder() -> Bool {
        focused = true
        input?.highlight(true)
        return true
    }

    override func resignFirstResponder() -> Bool {
        focused = false
        input?.highlight(inside)
        return true
    }

    override func mouseDown(with event: NSEvent) {
        guard let input, input.enabled else { return }
        window?.makeFirstResponder(self)
        let x = convert(event.locationInWindow, from: nil).x
        // Grabbing the thumb off-centre mustn't jump or round an existing value.
        let delta = x - input.thumb
        if abs(delta) <= SliderScale.inset {
            grabOffset = delta
        } else {
            grabOffset = 0
            input.move(x)
        }
    }

    override func mouseDragged(with event: NSEvent) {
        guard let input, input.enabled, let grabOffset else { return }
        input.move(convert(event.locationInWindow, from: nil).x - grabOffset)
    }

    override func mouseUp(with event: NSEvent) {
        grabOffset = nil
        input?.release()
    }

    override func keyDown(with event: NSEvent) {
        guard let input, input.enabled else { return super.keyDown(with: event) }
        switch event.keyCode {
        case 123, 125: input.adjust(-1)
        case 124, 126: input.adjust(1)
        default: super.keyDown(with: event)
        }
    }
}
