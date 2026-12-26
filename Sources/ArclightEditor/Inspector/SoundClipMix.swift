import ArclightCore
import SwiftUI

enum ClipMixParameter: String, CaseIterable {
    case level = "gain"
    case pan, fadeIn, fadeOut

    var title: String {
        switch self {
        case .level: "Level"
        case .pan: "Pan"
        case .fadeIn: "Fade in"
        case .fadeOut: "Fade out"
        }
    }

    var isFade: Bool { self == .fadeIn || self == .fadeOut }
    var unit: String { isFade ? "s" : "%" }

    var keywords: String {
        switch self {
        case .level: "level gain volume multiplier"
        case .pan: "pan stereo position left right center"
        case .fadeIn: "fade in fadein fade-in envelope"
        case .fadeOut: "fade out fadeout fade-out envelope"
        }
    }

    func matchesField(_ field: Field) -> Bool {
        field.name == rawValue
    }

    func snapped(_ proposed: Double, fps: Double) -> Double {
        if isFade { return (proposed * fps).rounded() / fps }
        if self == .pan && abs(proposed) < 4 { return 0 }
        return proposed.rounded()
    }

    func value(in ref: AudioRef) -> Double {
        switch self {
        case .level: (ref.gain ?? 1) * 100
        case .pan: (ref.pan ?? 0) * 100
        case .fadeIn: ref.fadeIn ?? 0
        case .fadeOut: ref.fadeOut ?? 0
        }
    }

    func parse(_ text: String) -> Double? {
        let input = text.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: ",", with: ".")
        guard let v = Double(input), v.isFinite else { return nil }
        switch self {
        case .level: return (0...400).contains(v) ? v : nil
        case .pan: return (-100...100).contains(v) ? v : nil
        case .fadeIn, .fadeOut: return v >= 0 ? v : nil
        }
    }

    func apply(_ value: Double, to ref: inout AudioRef) {
        switch self {
        case .level: ref.gain = value == 100 ? nil : value / 100
        case .pan: ref.pan = value == 0 ? nil : value / 100
        case .fadeIn: ref.fadeIn = value == 0 ? nil : value
        case .fadeOut: ref.fadeOut = value == 0 ? nil : value
        }
    }
}

struct SoundClipMixRow: View {
    let doc: EditorDocument
    let key: SoundClipKey
    let ref: AudioRef
    let parameter: ClipMixParameter
    let span: Double
    @State private var dragging = false
    @State private var draft: Double?

    private var range: ClosedRange<Double> {
        switch parameter {
        case .level: 0...400
        case .pan: -100...100
        case .fadeIn, .fadeOut: 0...max(1 / doc.fps, span)
        }
    }

    private var hint: String {
        switch parameter {
        case .level: "0 to 400%. 100% plays at the original level."
        case .pan: "−100% left, 0% center, 100% right."
        case .fadeIn, .fadeOut: "Enter seconds or drag in steps of one frame."
        }
    }

    private func commit(_ value: Double) {
        guard value != parameter.value(in: ref) else { return }
        doc.editSoundClip(key) { parameter.apply(value, to: &$0) }
    }

    var body: some View {
        let value = draft ?? parameter.value(in: ref)
        let label = "\(fmt(value)) \(parameter.unit)"
        HStack(spacing: 6) {
            HStack(spacing: 4) {
                Text(parameter.title).font(UI.small).foregroundStyle(UI.label2)
                if parameter == .pan && value != 0 {
                    Button {
                        commit(0)
                    } label: {
                        Text(value < 0 ? "L" : "R").font(UI.monoSmall).frame(width: 16, height: 22)
                    }
                    .buttonStyle(.plain).foregroundStyle(UI.dim).cursor(.pointingHand)
                    .accessibilityLabel("Center pan").help("Center pan")
                }
            }.frame(width: 50, alignment: .leading)
            ThemedSlider(
                value: Binding(
                    get: { min(range.upperBound, max(range.lowerBound, value)) },
                    set: { v in
                        if dragging {
                            draft = min(range.upperBound, parameter.snapped(v, fps: doc.fps))
                        } else {
                            // Fine keyboard steps must be able to leave the pan detent.
                            commit(v)
                        }
                    }),
                in: range, step: parameter.isFade ? 1 / doc.fps : 1,
                onEditingChanged: { active in
                    dragging = active
                    if !active, let draft {
                        commit(draft)
                        self.draft = nil
                    }
                }
            )
            .accessibilityLabel(parameter.title)
            .accessibilityValue(label)
            TextCommitField(text: fmt(value), mono: true) { input in
                guard let number = parameter.parse(input) else {
                    doc.flash(hint)
                    return
                }
                commit(number)
            }
            .multilineTextAlignment(.trailing)
            .frame(width: 66)
            .accessibilityLabel("\(parameter.title) in \(parameter.isFade ? "seconds" : "percent")")
            Text(parameter.unit).font(UI.monoSmall).foregroundStyle(UI.dim).frame(width: 10)
        }
        .help(parameter.isFade ? "\(hint) Current fade: \(fmt((value * doc.fps).rounded())) frames." : hint)
    }
}
