import Foundation

public struct DirectorRequest: Sendable {
    public var brief: String
    public var userTurns: [String]
    public var resolutionsByTurn: [Int: NegationResolution] = [:]
    public var pickedWorlds: [ChatChoice.Option]

    public init(brief: String, userTurns: [String] = [], pickedWorlds: [ChatChoice.Option] = []) {
        self.brief = brief
        self.userTurns = userTurns.isEmpty && !brief.isEmpty ? [brief] : userTurns
        self.pickedWorlds = pickedWorlds
    }

    /// The picture review sees the current assignment. Audio feedback and picked worlds
    /// also need the earlier turns, with each resolution tied to its original turn.
    public init(transcript: ChatTranscript, style: StyleProfile? = nil) {
        self.init(brief: "")
        var notes: [String] = []
        var retryRequest: String?
        for item in transcript.items {
            if let hold = item.reviewHold { retryRequest = hold.dismissed ? nil : hold.retryRequest }
            if item.kind == .choice { retryRequest = nil }
            if item.kind == .user {
                // A held review preserves the assignment through retries and follow-ups.
                if item.text == retryRequest { continue }
                if retryRequest == nil { notes.removeAll(keepingCapacity: true) }
                notes.append(String(item.text.prefix(3000)))
                appendTurn(item.text, feedback: item.audioFeedback)
            } else if let choice = item.choice, let answer = choice.answer {
                if choice.stage == .brief, let body = choice.body, !answer.picked.isEmpty || answer.comment.isEmpty {
                    notes.append(String(body.prefix(1600)))
                }
                if choice.stage == .world {
                    for id in answer.picked {
                        guard let world = choice.options.first(where: { $0.id == id }) else { continue }
                        pickedWorlds.append(world)
                        let summary = world.reviewSummary("World: \(world.title)")
                        notes.append(String(summary.prefix(800)))
                    }
                    appendTurn(answer.comment)
                }
                if !answer.comment.isEmpty { notes.append(String(answer.comment.prefix(800))) }
                for note in answer.frameNotes ?? [] {
                    notes.append("Option \(note.optionID), frame \(note.beat + 1): \(note.text.prefix(300))")
                }
            }
        }
        brief = Self.compose(notes, style: style)
    }

    private mutating func appendTurn(_ text: String, feedback: NegationResolution? = nil) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        if let feedback { resolutionsByTurn[userTurns.count] = feedback }
        userTurns.append(trimmed)
    }

    private static func compose(_ notes: [String], style: StyleProfile?) -> String {
        var result = notes.joined(separator: "\n")
        if result.count > 5000 {
            // Keep the opening premise as well as the most recent frame corrections.
            result = String(result.prefix(2498)) + "\n…\n" + result.suffix(2499)
        }
        guard let style else { return result }
        let palette = style.palette.trimmingCharacters(in: .whitespacesAndNewlines)
        let avoid = style.avoid.joined(separator: ", ")
        if !palette.isEmpty { result += "\nProject palette: \(palette.prefix(500))" }
        if !avoid.isEmpty { result += "\nProject exclusions: \(avoid.prefix(500))" }
        return result
    }
}

extension ChatTranscript {
    /// Only the assignment, choices and feedback reach the independent reviewer.
    public var visualBrief: String { visualBrief(in: nil) }

    public func visualBrief(in style: StyleProfile?) -> String {
        DirectorRequest(transcript: self, style: style).brief
    }
}

extension ChatChoice.Option {
    func reviewSummary(_ heading: String) -> String {
        var parts = [heading]
        if let tags, !tags.isEmpty { parts.append("(\(tags.joined(separator: ", ")))") }
        if let note, !note.isEmpty { parts.append("— \(note)") }
        var refs: [String] = []
        if let visual {
            let times = visual.times.map { String(format: "%g", $0) }.joined(separator: ", ")
            refs.append("scene \(visual.scene) at \(times)s")
        }
        if let sound { refs.append("motif \(sound.clip.src)") }
        if !refs.isEmpty { parts.append("[\(refs.joined(separator: " · "))]") }
        return parts.joined(separator: " ")
    }
}
