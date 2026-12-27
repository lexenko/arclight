import ArclightCore
import SwiftUI

/// Add a pair of ordinary text keys at the playhead. The operation never removes
/// later wording, edits an expression, or breaks an inline styled span apart.
struct TextChangeEdit {
    let before: String
    let start: Double
    let end: Double
    let text: Prop
    let options: [String: JSONValue]

    static func supports(_ node: Node) -> Bool {
        guard node.type == "text", node.props["runs"] == nil else { return false }
        if case .expr? = node.props["text"] { return false }
        return node.props["textChange"]?.isAnimated != true
    }

    init?(_ node: Node, at time: Double, duration: Double, fps: Double) {
        guard Self.supports(node), fps > 0 else { return nil }
        let prop = node.props["text"] ?? .value("Text")
        let local = AnimationPresets.snap(max(0, time - (node.start ?? 0)), fps)
        let options = node.props["textChange"]?.rawValue(at: local)?.object ?? [:]
        let wanted = options["duration"]?.double ?? 0.45
        let available = min(duration, node.end ?? duration) - (node.start ?? 0)
        var limit = available
        if case .keys(let old) = prop {
            limit = min(limit, old.first(where: { $0.t > local + 0.0001 })?.t ?? available)
        }
        let finish = min(AnimationPresets.snap(local + wanted, fps), (ceil(limit * fps - 1e-6) - 1) / fps)
        guard finish - local >= 2 / fps - 1e-6, let source = prop.rawValue(at: local)?.string else { return nil }
        self.text = prop
        self.options = options
        self.before = source
        self.start = local
        self.end = finish
    }

    func properties(next: String, by: String) -> [String: Prop] {
        guard next != before, !next.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return [:] }
        var motion = options
        motion["by"] = .string(by)
        var first = Keyframe(t: start, v: .string(before))
        if case .keys(let old) = text, let existing = old.first(where: { abs($0.t - start) < 1e-4 }) {
            first = existing
        }
        let keys = [first, Keyframe(t: end, v: .string(next))]
        return ["text": text.mergingKeys(keys), "textChange": .value(.object(motion))]
    }
}

struct TextChangeEditor: View {
    let doc: EditorDocument
    let node: Node
    @Environment(\.dismiss) private var dismiss
    @State private var next = ""
    @State private var by = "word"
    @FocusState private var typing: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Change text").font(.headline)
            if let edit = TextChangeEdit(node, at: doc.time, duration: doc.scene.duration, fps: doc.fps) {
                Text(edit.before).font(.title3).lineLimit(3).foregroundStyle(UI.label2)
                FieldBox {
                    TextField("Next phrase", text: $next, axis: .vertical).lineLimit(1...4)
                        .focused($typing).padding(.vertical, 5)
                }
                .overlay(RoundedRectangle(cornerRadius: 6).stroke(typing ? UI.label2.opacity(0.6) : .clear))
                .cursor(.iBeam)
                HStack(spacing: 12) {
                    Text("Keep matching").fixedSize()
                    AnimatedTabs(options: ["word", "char"], selection: $by, fill: true) {
                        $0 == "word" ? "Words" : "Letters"
                    }
                }
                Text("Shared text stays visible. The match setting applies to all text changes on this layer.")
                    .font(.callout).foregroundStyle(UI.dim).fixedSize(horizontal: false, vertical: true)
                HStack {
                    Text("\(fmt(((edit.end - edit.start) * 100).rounded() / 100)) s at playhead")
                        .font(.caption).foregroundStyle(UI.dim)
                    Spacer()
                    cancel
                    Button("Add change") {
                        let props = edit.properties(next: next, by: by)
                        guard !props.isEmpty else { return }
                        doc.applyProps(node.id, props)
                        doc.time = doc.sceneTime(.node(node.id), local: edit.end)
                        dismiss()
                    }
                    .buttonStyle(PillButtonStyle(primary: true)).keyboardShortcut(.defaultAction)
                    .disabled(edit.properties(next: next, by: by).isEmpty)
                }
                .onAppear {
                    by = edit.options["by"]?.string ?? "word"
                    typing = true
                }
            } else {
                Text("Move the playhead earlier to leave room before the next text key or the layer’s end.")
                    .fixedSize(horizontal: false, vertical: true)
                HStack {
                    Spacer(); cancel
                }
            }
        }
        .font(UI.font).foregroundStyle(UI.text)
        .frame(width: 340, alignment: .leading).padding(20).background(UI.panel)
    }

    private var cancel: some View {
        Button("Cancel") { dismiss() }.buttonStyle(PillButtonStyle()).keyboardShortcut(.cancelAction)
    }
}
