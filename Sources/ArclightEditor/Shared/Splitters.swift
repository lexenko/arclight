import AppKit
import ArclightCore
import SwiftUI

struct ResizeHandle: View {
    @Binding var height: Double
    @State private var start: Double?
    @State private var hover = false
    var body: some View {
        ZStack {
            UI.panel
            Rectangle().fill(hover || start != nil ? UI.faint : UI.border).frame(height: hover || start != nil ? 2 : 1)
        }
        .frame(height: 7).hitArea()
        .onHover { hover = $0 }
        .cursor(.resizeUpDown)
        .gesture(
            DragGesture(minimumDistance: 1, coordinateSpace: .global).onChanged { g in
                if start == nil { start = height }
                height = min(max(start! - Double(g.translation.height), 140), 700)
            }.onEnded { _ in start = nil }
        )
        .zIndex(10)
    }
}

struct SideResizeHandle: View {
    @Binding var width: Double
    let range: ClosedRange<Double>
    let growsRight: Bool
    var defaultWidth: Double? = nil
    // For text-heavy panes preview the new boundary without reflowing every message on each mouse event.
    var previewWidth: Double? = nil
    @State private var pending: Double?
    @State private var start: Double?
    @State private var press = PressTracker()
    @State private var hover = false
    var body: some View {
        ZStack {
            UI.panel
            Rectangle().fill(hover || start != nil ? UI.faint : UI.border).frame(width: hover || start != nil ? 2 : 1)
        }
        .frame(width: 7).hitArea()
        .overlay {
            if let pending, let start, previewWidth != nil {
                Rectangle().fill(UI.accent).frame(width: 2)
                    .overlay(alignment: .top) {
                        Text("\(Int(pending)) px").font(UI.monoSmall).foregroundStyle(UI.onAccent)
                            .padding(6).background(UI.accent, in: RoundedRectangle(cornerRadius: 5))
                            .fixedSize().padding(.top, 12)
                    }
                    .offset(x: (pending - start) * (growsRight ? 1 : -1)).allowsHitTesting(false)
            }
        }
        .onHover { hover = $0 }
        .cursor(.resizeLeftRight)
        .gesture(
            DragGesture(minimumDistance: 0, coordinateSpace: .global).onChanged { g in
                if !press.isPressed { press.begin() }
                guard press.update(g.translation) else { return }
                if start == nil { start = previewWidth ?? width }
                let d = Double(g.translation.width) * (growsRight ? 1 : -1)
                let next = min(max((start! + d).rounded(), range.lowerBound), range.upperBound)
                if previewWidth != nil { pending = next } else if next != width { width = next }
            }.onEnded { _ in
                if let pending, pending != start { width = pending }
                pending = nil
                start = nil
                if press.end(), (NSApp.currentEvent?.clickCount ?? 1) >= 2, let d = defaultWidth {
                    withMotion(UI.snappy) { width = d }
                }
            }
        )
        .zIndex(10)
        .help("Drag to resize · double-click to reset")
    }
}
