import ArclightPrompts

/// Shared by the in-app assistants and the editor's MCP guide.
public enum ArtDirection {
    /// Keep the initial instructions and standalone MCP guide in agreement.
    public static let artwork = Prompt.text("Skills/illustration")

    public static let sourceCheck = Prompt.text("Review/source")

    public static let motion = Prompt.text("Skills/staging")

    public static let standard = Prompt.text("Runtime/art", ["motion": motion, "artwork": artwork])

    public static let guide = Prompt.text(
        "Skills/art-direction", ["motion": motion, "artwork": artwork, "sourceCheck": sourceCheck])

    public static let stillReview = Prompt.text("Review/still")

    public static let comparisonReview = Prompt.text("Review/comparison")

    public static let sequenceReview = Prompt.text("Review/sequence")
}

extension ArtDirection {
    /// Vary craft, camera and storytelling independently across blank conversations.
    /// Reuse the conversation ID so reconnecting or confirming the brief never rolls a new suggestion.
    public static func opening(for conversation: String, exploreLooks: Bool = true) -> String {
        let start = study(for: conversation)
        if !exploreLooks {
            return Prompt.text(
                "Studies/direct",
                [
                    "story": start.story, "technique": start.technique, "viewpoint": start.viewpoint,
                    "colour": start.colour,
                ])
        }
        return Prompt.text(
            "Studies/alternatives",
            [
                "colour": start.colour, "otherColour": start.otherColour, "light": start.light,
                "technique": start.technique, "viewpoint": start.viewpoint, "action": start.action,
                "alternative": start.alternative, "otherAction": start.otherAction,
            ])
    }

    struct Study {
        let technique: String
        let viewpoint: String
        let light: String
        let colour: String
        let otherColour: String
        let alternative: String
        let story: String
        let action: String
        let otherAction: String
    }

    static let media = Prompt.text("Studies/media").components(separatedBy: "\n\n").map {
        $0.components(separatedBy: "\n")
    }

    static func study(for conversation: String) -> Study {
        // Describe how to construct the image, leaving the subject and palette to the commission.
        let families = media
        let viewpoints = Prompt.text("Studies/viewpoints").components(separatedBy: "\n")
        let lighting = Prompt.text("Studies/lighting").components(separatedBy: "\n")
        let colours = Prompt.text("Studies/colours").components(separatedBy: "\n")
        let stories = Prompt.text("Studies/stories").components(separatedBy: "\n")
        let actions = Prompt.text("Studies/actions").components(separatedBy: "\n")
        var seed = conversation.utf8.reduce(UInt64(0)) { ($0 &* 31) &+ UInt64($1) }
        func pick<T>(_ choices: [T]) -> T {
            let count = UInt64(choices.count)
            let index = Int(seed % count)
            seed /= count
            return choices[index]
        }
        // Pick the process first so a large collection of drawing techniques cannot dominate both looks.
        let family = pick(families)
        let technique = pick(family)
        let viewpoint = pick(viewpoints)
        let light = pick(lighting)
        let alternative = pick(pick(families.filter { $0 != family }))
        let story = pick(stories)
        let colour = pick(colours)
        let otherColour = pick(colours.filter { $0 != colour })
        let action = pick(actions)
        return Study(
            technique: technique, viewpoint: viewpoint, light: light, colour: colour,
            otherColour: otherColour, alternative: alternative, story: story,
            action: action, otherAction: pick(actions.filter { $0 != action }))
    }
}
