import ArclightPrompts
import Foundation

extension ChatChoice {
    public func resultText(_ a: Answer) -> String {
        let comment = a.comment.trimmingCharacters(in: .whitespacesAndNewlines)
        let notes = (a.frameNotes ?? []).compactMap(frameFeedback)
        if !notes.isEmpty {
            var lines = [
                Prompt.text("Runtime/Orchestration/feedback", ["stage": stage.label])
            ]
            if options.count > 1, !a.picked.isEmpty {
                lines.append("Preferred options: \(a.picked.joined(separator: ", ")).")
            }
            if !comment.isEmpty { lines.append("Overall feedback: \(comment)") }
            return (lines + notes).joined(separator: "\n")
        }
        if a.typed { return "\(stage.label): the user answered in their own words: \(comment)" }
        if options.isEmpty {
            return comment.isEmpty
                ? "\(stage.label): the user confirmed it as is."
                : "\(stage.label): the user wants changes: \(comment)"
        }
        let picked = a.picked.compactMap { id in options.first { $0.id == id } }
        var s: String
        if picked.isEmpty {
            s = "\(stage.label): the user picked none of the options."
        } else {
            s =
                "\(stage.label): the user picked "
                + picked.map(pickedDescription).joined(separator: " and ")
                + "."
        }
        if stage == .world, picked.isEmpty {
            // A fresh session also needs to know which ideas were already offered.
            let prior = options.map { [$0.title, $0.note].compactMap { $0 }.joined(separator: " — ") }
            if let data = try? JSONEncoder().encode(prior) {
                s += " Earlier options (unselected, context only): " + String(decoding: data, as: UTF8.self)
            }
        }
        if stage == .world, !picked.isEmpty {
            s += " " + Prompt.text("Runtime/Orchestration/world-selection")
        }
        if stage == .look, picked.contains(where: { $0.visual != nil }) {
            s +=
                " " + Prompt.text("Runtime/Orchestration/selection")
        }
        if !comment.isEmpty { s += " Their comment: \(comment)" }
        return s
    }

    /// Saved notes can outlive a preview or refer to a removed frame.
    /// Both reply text and the editor must resolve the same storyboard beat.
    package func storyboardFrame(for note: FrameNote) -> (option: Option, scene: String, time: Double)? {
        guard stage == .storyboard, let option = options.first(where: { $0.id == note.optionID }),
            let visual = option.visual, !visual.loop, visual.times.indices.contains(note.beat)
        else { return nil }
        return (option, visual.scene, visual.times[note.beat])
    }

    private func frameFeedback(_ note: FrameNote) -> String? {
        guard let (option, scene, time) = storyboardFrame(for: note) else { return nil }
        let text = note.text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return nil }
        let target = "\(option.id) (“\(option.title)”) · scene \(scene)"
        return "- \(target) · frame \(note.beat + 1) · t=\(time)s — \(text)"
    }

    private func pickedDescription(_ option: Option) -> String {
        let title = "\(option.id) (“\(option.title)”)"
        if stage == .world {
            var parts = [title]
            if let tags = option.tags, !tags.isEmpty {
                parts.append("[\(tags.joined(separator: " · "))]")
            }
            if let note = option.note, !note.isEmpty { parts.append("— \(note)") }
            var refs: [String] = []
            if let visual = option.visual {
                let times = visual.times.map { String(format: "%g", $0) }.joined(separator: ", ")
                refs.append("scene \(visual.scene) at \(times)s")
            }
            if let sound = option.sound {
                refs.append("motif \(sound.clip.src)")
            }
            if !refs.isEmpty { parts.append("[\(refs.joined(separator: " · "))]") }
            return parts.joined(separator: " ")
        }
        guard stage == .look, let visual = option.visual, let time = visual.times.first else {
            return title
        }
        if visual.loop { return "\(title) [scene \(visual.scene), motion at \(visual.times)s]" }
        return "\(title) [scene \(visual.scene), t=\(time)s]"
    }
}
