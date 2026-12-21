/// Shared by the in-app assistants and the editor's MCP guide.
public enum ArtDirection {
    public static let standard = """
        For new work with open art direction call guide({topic:"direction", treatment:"…"}) before drawing. \
        Use topic "art_direction" for direct builds. In treatment name the easiest way to misread the brief \
        and the visible detail that will rule it out. Skip treatment for edits, references and settled looks.
        """

    public static let guide = """
        # Motion art direction
        Keep every user constraint and approved decision. For an open brief, find the smallest observation \
        that makes this unmistakably their story. Give it space to register. Choose a specific place, an \
        unexpected behaviour or a revealing physical detail. Let it determine where the camera belongs.

        Each open Look should discover a different way to show the same event. Change the action you catch \
        and how the subject is drawn. Two views of the same invented gesture count as one idea.

        Let the medium shape the silhouette, light and transitions. Inspect anatomy and points of contact. \
        For illustration see guide("marks") for compact inline SVG strokes in asset_write. Separate moving \
        parts and respect cost approvals. Question unrequested defaults like centred badges, interchangeable \
        figures, retro posters and teal with amber.

        For a sequence revisit the chosen artwork. Keep its hand and colour logic. Give each cut a job. \
        Read the renders without captions. Redraw weak shots and check the result before presenting.
        """

    public static let stillReview = """
        Inspect the subject. Does its construction show the chosen medium? Could you recognise the action in \
        silhouette? If decoration is doing the work, rebuild the subject or the staging and inspect it again.
        """

    public static let comparisonReview = """
        If these are open Look alternatives, cover the stronger one. Would you deliver the other on its own? \
        Compare the shapes and the way each image makes light and volume. Redraw a weaker or interchangeable \
        option and inspect the pair again. Preserve a requested comparison of one property.
        """

    public static let sequenceReview = """
        Read the pictures without captions. What other story could a stranger see? Find the visible evidence \
        that rules it out where the brief requires clarity. Check cause, contact and consequence, especially \
        what must be inferred. Preserve deliberate ambiguity and repetition. Restage interchangeable or misleading \
        shots and render the sequence again before showing it.
        """
}

extension ArtDirection {
    /// Vary craft, camera and storytelling independently across blank conversations.
    /// Reuse the conversation ID so reconnecting or confirming the brief never rolls a new suggestion.
    public static func opening(for conversation: String, exploreLooks: Bool = true) -> String {
        let start = study(for: conversation)
        if !exploreLooks {
            return """
                <creative_direction>
                For a new film only where art direction is open. First decide what the audience must see. \
                For a sequence, build the idea around this constraint: \(start.story)
                Carry one visual language through the cuts: \(start.technique).
                Camera study: \(start.viewpoint) Find the palette in the setting and its light.
                Override any part that conflicts with the brief, references, clarity or approved decisions. \
                Never save this as a preference. Ignore for edits and nonvisual requests.
                </creative_direction>
                """
        }
        return """
            <creative_direction>
            Optional starting points for a new, open commission. First decide what the audience must see. \
            Keep only ideas that serve it. User requests, references and approved choices always win.
            A possible hand: \(start.technique). Camera study: \(start.viewpoint) For a sequence: \(start.payoff)
            If exploring another open Look, consider \(start.alternative).
            Never save these suggestions as preferences. Ignore for edits and nonvisual requests.
            </creative_direction>
            """
    }

    struct Study {
        let technique: String
        let viewpoint: String
        let payoff: String
        let alternative: String
        let story: String
    }

    static func study(for conversation: String) -> Study {
        // Describe how to construct the image, leaving the subject and palette to the commission.
        let materials = [
            "wood engraving. Start with a solid dark block. Cut tapering slivers of bare paper around the form, bending the cuts with its muscles and planes. Reserve uncut black",
            "paper theatre. Model depth with folded planes of coloured card, glimpses of the pale cut edge and cast shadows that widen with the gap to the next plane",
            "charcoal. Mass broad rubbed shadows on a luminous page. Lift the lights with an eraser, lose edges in the atmosphere and sharpen only the point of action",
            "a photographic negative. Make the objects block the light. Leave bone-white silhouettes with translucent internal structures, soft penumbras and sharp contact edges on a deep single-colour field",
            "a pen study on tracing paper. Build volume from fine searching contours and translucent cutaways. Leave most of the sheet bare. Spend one spot ink on the action",
            "a miniature clay set. Sculpt rounded, slightly uneven volumes with indentations and seams. Use broad reflected light and the deep shadow where forms touch",
            "opaque gouache. Block in a few luminous colour masses. Turn surfaces with broken, interlocking strokes of neighbouring hues. Let a contrasting underpainting show through the gaps",
            "a broad ink brush. Let each mark run from saturated pressure to a split dry tip. Leave gaps for the eye to close. Give untouched space a strong shape",
            "coloured pencil on toned stock. Build every shadow from crossing strokes of different hues. Burnish small highlights and leave the ground visible in midtones",
            "watercolour. Stack translucent stains on white, pool pigment against irregular edges, let wet shapes bleed together and reserve untouched paper for light",
        ]
        let viewpoints = [
            "Open in extreme close-up at the point of contact. Reveal the surrounding world later.",
            "Open through the eyes of someone caught up in the action. Let the foreground put us there.",
            "Open on the event seen only in a reflection or a cast shadow. Reveal its source later.",
            "Open looking straight down. Stage the action across the entire plane, edge to edge.",
            "Open at ground level with something close enough to dwarf the subject.",
            "Open in a wide shot with the action small but legible in a very particular place.",
            "Open looking along the axis of motion. Stage the action coming right at us through deep space.",
            "Open from inside the subject looking out. Let its structure shape the frame.",
        ]
        let payoffs = [
            "Pull back at the end. Reveal how the event changes a whole place, with activity at several depths.",
            "End on an absence. Show the trace left behind so we can reconstruct the event.",
            "Make two apparently unrelated shapes resolve into one meaningful image in the last shot.",
            "End on a small physical consequence in the surroundings. Keep the source just out of frame.",
            "End in a wide shot. Let an exchange between figures tell the story entirely through their body language.",
        ]
        // With no Look exploration, vary what carries the story as well as how it is drawn.
        let stories = [
            "Follow an incidental witness. What do they notice before anyone else, and what are they doing differently by the end?",
            "Tell it through the material itself. Stay close enough to see it change under force. Let physical traces carry the cuts. Keep any unrequested cast off screen.",
            "Catch an ordinary routine in a very specific place. Let the event interrupt it. The scale of its effect should surprise us when we pull back.",
            "Follow one distinctive movement. Find it again in a different subject at a different scale. Make the match in their silhouettes without adding a graphic symbol.",
            "Work backwards from a small, unexpected consequence. Plant its cause in the first image. Make the last shot change how we read the first.",
        ]
        var seed = conversation.utf8.reduce(UInt64(0)) { ($0 &* 31) &+ UInt64($1) }
        func pick(_ choices: [String]) -> String {
            let count = UInt64(choices.count)
            let index = Int(seed % count)
            seed /= count
            return choices[index]
        }
        let technique = pick(materials)
        let viewpoint = pick(viewpoints)
        let payoff = pick(payoffs)
        let alternative = pick(materials.filter { $0 != technique })
        return Study(
            technique: technique, viewpoint: viewpoint, payoff: payoff, alternative: alternative, story: pick(stories))
    }
}
