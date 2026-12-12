import SwiftUI

struct FieldDraft: Equatable {
    private(set) var text: String
    private(set) var base: String

    init(_ value: String) { text = value; base = value }

    var isDirty: Bool { text != base }

    mutating func edit(_ s: String) { text = s }

    mutating func sync(_ value: String, focused: Bool) {
        if !focused || !isDirty { text = value }
        base = value
    }

    mutating func finish(_ value: String) -> String? {
        let out = isDirty && text != value ? text : nil
        text = value; base = value
        return out
    }
}

struct TextCommitField: View {
    let text: String
    var mono = false
    var multiline = false
    var placeholder = ""
    var emphasized = false
    let commit: (String) -> Void
    @State private var draft = FieldDraft("")
    @FocusState private var focused: Bool

    var body: some View {
        let binding = Binding(get: { draft.text }, set: { draft.edit($0) })
        FieldBox {
            Group {
                if multiline {
                    TextField(placeholder, text: binding, axis: .vertical).lineLimit(1...6)
                } else {
                    TextField(placeholder, text: binding)
                }
            }
            .font(mono ? UI.mono : UI.font)
            .foregroundStyle(emphasized ? UI.accent : UI.text)
            .focused($focused)
            .onSubmit {
                if let s = draft.finish(text) { commit(s) }
                DispatchQueue.main.async { endEditing() }
            }
            .padding(.vertical, multiline ? 4 : 0)
        }
        .overlay(RoundedRectangle(cornerRadius: 6).stroke(focused ? UI.label2.opacity(0.6) : .clear, lineWidth: 1))
        .cursor(.iBeam)
        .onAppear { draft = FieldDraft(text) }
        .onChange(of: text) { _, t in draft.sync(t, focused: focused) }
        .onChange(of: focused) { _, f in if !f, let s = draft.finish(text) { commit(s) } }
    }
}

struct MetaField: View {
    let label: String
    let value: Double?
    var unit: String? = nil
    let commit: (Double?) -> Void
    var body: some View {
        HStack(spacing: 6) {
            Text(label).font(UI.small).foregroundStyle(UI.label2).frame(width: UI.labelWidth, alignment: .leading)
            TextCommitField(text: value.map(fmt) ?? "", mono: true, placeholder: "—") { s in
                commit(Double(s.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: ",", with: ".")))
            }
            .frame(maxWidth: 120)
            if let unit { Text(unit).font(UI.monoSmall).foregroundStyle(UI.faint) }
            Spacer(minLength: 0)
        }
    }
}

struct StepperField: View {
    let value: Int
    let min: Int?
    let max: Int?
    var emphasized = false
    let commit: (Int) -> Void

    var body: some View {
        HStack(spacing: 4) {
            TextCommitField(text: String(value), mono: true, emphasized: emphasized) { s in
                if let d = Double(s.trimmingCharacters(in: .whitespaces)) { commit(clamp(Int(d.rounded()))) }
            }
            stepButton("minus") { commit(clamp(value - 1)) }
            stepButton("plus") { commit(clamp(value + 1)) }
        }
    }

    private func clamp(_ v: Int) -> Int { Swift.min(max ?? .max, Swift.max(min ?? .min, v)) }

    private func stepButton(_ s: String, _ a: @escaping () -> Void) -> some View {
        Button(action: a) {
            Image(systemName: s).font(.system(size: 9, weight: .bold)).foregroundStyle(UI.label2)
                .frame(width: 22, height: 26)
                .background(RoundedRectangle(cornerRadius: 6).fill(UI.field))
                .overlay(RoundedRectangle(cornerRadius: 6).stroke(UI.fieldBorder, lineWidth: 1))
                .hitArea()
        }
        .buttonStyle(.plain).cursor(.pointingHand)
    }
}
