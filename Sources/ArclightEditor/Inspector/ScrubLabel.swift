import AppKit
import SwiftUI

struct ScrubLabel: View {
    enum Phase { case began, changed, ended }
    let text: String
    let value: Double?
    let fine: Bool
    let enabled: Bool
    var animated = false
    var step: Double? = nil
    var width: CGFloat = UI.labelWidth
    var dimmed = false
    var doc = ""
    var axis = false
    let onScrub: (Double, Phase) -> Void
    @State private var start: Double?

    var body: some View {
        HStack(spacing: 4) {
            Text(text).font(axis ? .system(size: 9.5, weight: .medium) : UI.small)
                .foregroundStyle(axis ? UI.faint : dimmed ? UI.dim : UI.label2).lineLimit(1).truncationMode(.tail)
            if animated { Circle().fill(UI.accent.opacity(0.8)).frame(width: 4, height: 4) }
        }
        .fixedSize(horizontal: axis, vertical: false)
        .frame(width: axis ? nil : width, alignment: .leading)
        .frame(minHeight: axis ? 22 : nil)
        .hitArea()
        .cursor(enabled ? .resizeLeftRight : .arrow)
        .help(
            enabled
                ? (doc.isEmpty ? "" : doc + "\n") + "Drag to change · ⇧ faster · ⌥ finer" : (doc.isEmpty ? text : doc)
        )
        .gesture(
            DragGesture(minimumDistance: 2).onChanged { g in
                guard enabled, let v = value else { return }
                if start == nil { endEditing(); start = v; onScrub(v, .began) }
                var step = self.step ?? (fine ? 0.005 : 1)
                let m = NSEvent.modifierFlags
                if m.contains(.shift) { step *= 10 }
                if m.contains(.option) { step *= 0.1 }
                var nv = start! + Double(g.translation.width) * step
                if self.step != nil {
                    let q = min(1, step)
                    nv = (nv / q).rounded() * q
                    nv = rounded(nv, places: 4)
                } else {
                    nv = rounded(nv, places: fine ? 3 : 1)
                }
                onScrub(nv, .changed)
            }.onEnded { _ in
                if start != nil { onScrub(value ?? 0, .ended) }; start = nil
            })
    }
}

struct VectorFields: View {
    let labels: [String]
    let values: [Double]
    var emphasized = false
    var dimmed = false
    var scrubStep: Double? = nil
    var scrub: ((Int, Double, ScrubLabel.Phase) -> Void)? = nil
    let commit: (Int, Double) -> Void

    var body: some View {
        HStack(spacing: 4) {
            ForEach(Array(labels.enumerated()), id: \.offset) { i, l in
                HStack(spacing: 3) {
                    if let scrub, i < values.count {
                        ScrubLabel(
                            text: l, value: values[i], fine: false, enabled: true, step: scrubStep ?? 1, axis: true
                        ) { v, phase in
                            scrub(i, v, phase)
                        }
                    } else {
                        Text(l).font(.system(size: 9.5, weight: .medium)).foregroundStyle(UI.faint).fixedSize()
                    }
                    TextCommitField(
                        text: i < values.count ? fmt(values[i]) : "", mono: true, placeholder: "—",
                        emphasized: emphasized
                    ) { s in
                        if let d = Double(s.trimmingCharacters(in: .whitespaces)) { commit(i, d) }
                    }
                    .opacity(dimmed ? 0.55 : 1)
                }
            }
        }
    }
}
