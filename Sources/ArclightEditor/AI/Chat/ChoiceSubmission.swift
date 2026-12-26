import ArclightCore
import SwiftUI

enum ChoiceSelection {
    static func initial(for choice: ChatChoice, answer: ChatChoice.Answer?) -> [String] {
        answer?.picked ?? (choice.options.count == 1 ? [choice.options[0].id] : [])
    }

    static func toggling(_ id: String, in picked: [String], for choice: ChatChoice) -> [String] {
        if choice.options.count == 1 { return [id] }
        if picked.contains(id) { return picked.filter { $0 != id } }
        return choice.multiple ? picked + [id] : [id]
    }
}

extension ChatController {
    var canSubmitChoice: Bool { hasCredentials || running }
}

/// The sidebar and large viewer submit the same selection and feedback.
struct ChoiceSubmission {
    let comment: String
    let enabled: Bool
    let title: String
    let primary: Bool

    init(_ choice: ChatChoice, picked: [String], comment: String, hasNotes: Bool) {
        primary = choice.stage != .world || !picked.isEmpty || !comment.isEmpty
        let trimmed = comment.trimmingCharacters(in: .whitespacesAndNewlines)
        if choice.stage == .world, picked.isEmpty, trimmed.isEmpty, !hasNotes {
            title = "Try new worlds"
            self.comment = "Show me different worlds with new situations and a different sound."
            enabled = true
            return
        }
        self.comment = trimmed
        enabled = choice.options.isEmpty || !picked.isEmpty || !self.comment.isEmpty || hasNotes
        if hasNotes {
            title = "Send feedback"
        } else if choice.options.count <= 1 {
            title = self.comment.isEmpty ? "Looks right" : "Send changes"
        } else if picked.isEmpty {
            title = self.comment.isEmpty ? (choice.multiple ? "Pick options" : "Pick one") : "Send comment"
        } else {
            title = picked.count == 1 ? "Go with \(picked[0])" : "Go with these"
        }
    }
}

struct ChoiceSubmitButton: View {
    let submission: ChoiceSubmission
    let chat: ChatController
    let confirm: () -> Void

    var body: some View {
        Button(submission.title, action: confirm)
            .buttonStyle(PillButtonStyle(primary: submission.primary))
            .fixedSize()
            .disabled(!submission.enabled || !chat.canSubmitChoice)
            .help(chat.canSubmitChoice ? "Send this choice to the AI" : "Connect a provider to send your choice")
    }
}
