import ArclightCore
import Foundation

// Keep drafts on the chat while its card scrolls offscreen or the large viewer closes.
@Observable final class ChoiceFrameNotes {
    private var choiceID: String?
    private var drafts: [String: [Int: String]] = [:]

    func text(for choice: ChatChoice, option: String, beat: Int) -> String {
        if choice.answer != nil {
            return notes(for: choice).first { $0.optionID == option && $0.beat == beat }?.text ?? ""
        }
        return choiceID == choice.id ? drafts[option]?[beat] ?? "" : ""
    }

    func set(_ text: String, for choice: ChatChoice, option: String, beat: Int) {
        guard choice.stage == .storyboard, choice.answer == nil else { return }
        if choiceID != choice.id {
            choiceID = choice.id
            drafts.removeAll()
        }
        drafts[option, default: [:]][beat] = text.isEmpty ? nil : text
    }

    func notes(for choice: ChatChoice) -> [ChatChoice.FrameNote] {
        if let answer = choice.answer {
            return (answer.frameNotes ?? []).filter { choice.storyboardFrame(for: $0) != nil }
        }
        guard choiceID == choice.id else { return [] }
        var result: [ChatChoice.FrameNote] = []
        for option in choice.options {
            guard let visual = option.visual, !visual.loop, let notes = drafts[option.id] else { continue }
            for beat in visual.times.indices {
                guard let text = notes[beat]?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty else {
                    continue
                }
                result.append(.init(optionID: option.id, beat: beat, text: text))
            }
        }
        return result
    }
}
