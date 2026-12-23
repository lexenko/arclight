/// Shared by the in-app assistants and the editor's MCP guide.
public enum ArtDirection {
    /// Keep the initial instructions and standalone MCP guide in agreement.
    public static let artwork = """
        Reuse good supplied or approved art first. Compare existing images with asset_list {preview:["a.png","b.png"]} \
        without creating a scene. \
        For new figurative illustration, anatomy, organic detail or photographic material, use an allowed \
        image generator for the subject even in the first draft. Prefer native image_gen \
        when available. Import its saved path via asset_import. Never re-encode or retry after access is denied. \
        For factual subjects, describe the major shapes, relative sizes and connections in the image prompt \
        before the finish. Leave out uncertain internal detail. Separate magnified views from the whole. \
        Keep independently moving parts separate. For related cutouts at similar scale, request one transparent \
        sheet with generous gutters and crop each part on its own layer. Keep hero details at full resolution. \
        Build type, precise diagrams and continuous geometry with editor layers. \
        Reserve SVG for graphic shapes, patterns or requested vector work. Never approximate complex subjects \
        with piles of primitives or hand-coded paths. If generation is unavailable or disallowed, simplify the \
        staging to something you can execute beautifully or ask for a source. Respect explicit media, privacy \
        and cost limits. Never switch to a paid service without approval.
        """

    public static let sourceCheck = """
        Check the source before staging it. Ignore its filename. Look at edge shapes and internal details in \
        isolation. What do they resemble? If a distracting likeness competes with the subject, change the \
        shapes causing it. Trace the functional parts, their connections and relative scale. For factual \
        art, prefer a supplied reference and simplify uncertain detail. If texture hides invented features, \
        repeated motifs replace anatomy or the material reads wrong, replace or simplify the source. Preserve \
        intentional abstraction. Do not spend a paid request on a retry without approval.
        """

    public static let motion = """
        Decide what changes on screen before choosing a style. Use the medium that makes that change clear. \
        For typography, animate the letterforms, spacing or line breaks to enact the words. Keep exact copy \
        editable and allow a clean read. For data, preserve units and baselines. Follow the same marks through \
        the change and verify the final values. For a product, reveal a distinctive feature in use. Protect its \
        silhouette, proportions and brand details. Use only the advice relevant to this commission.
        For narration, what does the first line make us expect? Stage that experience before revealing the answer. \
        Represent elapsed time through visible consequences or a change in a recurring action. Let the voice \
        carry facts where appropriate. Use concise names or quantities when helpful and permitted.
        Test the least convincing instant. A rigid cutout cannot flex or turn in depth. Change viewpoint, use \
        separate poses or reveal the consequence instead. Keep optional performers offscreen if the object \
        tells the story. Tie related motion to one contact or progress value. For an enabled Look, test a \
        single action in a playable loop at three times. Keep static choices still. Carry each subject’s \
        identity through comparisons. Follow the change into its result.
        """

    public static let standard = """
        For new open art direction call guide({topic:"direction", treatment:"…"}) before making assets. \
        Use topic "art_direction" for direct builds. State the intended visual idea and how the main subject \
        will be made. For motion include the change and riskiest detail. For open alternatives pitch two \
        different actions or viewpoints before naming media. For open colour identify the \
        predictable stock palette to set aside in this treatment. Skip the pitch for edits, references and settled looks.
        \(motion)
        \(artwork)
        """

    public static let guide = """
        # Motion art direction
        Honour the brief, references and approved work. Decide where the eye lands first and where it goes next. \
        What would be lost if you replaced the subject with an unrelated one? If nothing, rethink the action.
        \(motion)
        \(artwork)

        For open colour, test the proposed palette before generating. Why this hue? Try a concrete substitute \
        at equal lightness and contrast. What would the image lose? If the same answer fits both, you have \
        justified contrast alone. Find a colour decision in this scene's material, light or graphic process. \
        Specify that relationship in the image prompt and check that it survives the render. Preserve requested \
        colours. For open alternatives describe each in verbs with all style adjectives removed. If the \
        descriptions match, restage one. Change the viewer’s position, reveal or cause of the next shot. \
        Respect requested comparisons and fixed action.

        \(sourceCheck)
        Inspect at viewing size and close up. Carry approved artwork through the cuts. Verify the action without captions.
        """

    public static let stillReview = """
        Inspect the drawing and colour first. Trace the contours and contacts. Replace broken forms at the source. \
        Check the action in silhouette and remove effects that compete with the subject.
        """

    public static let comparisonReview = """
        Inspect each colour original independently. Trace contours through overlaps and inspect anatomy and contact \
        at full resolution. Replace malformed art, using image generation for complex subjects when allowed. \
        Check for competing accents and habitual colour schemes. Use the smaller studies for hierarchy. \
        Would you present each alone? Replace weak options and compare again. Respect controlled variations.
        """

    public static let sequenceReview = """
        What does the opening promise? Check the result and trace what changed. Include the crucial instant \
        and its neighbours. For distinct pulses include the reset. For type or data verify the actual words \
        and quantities. Reuse this sheet for ask_choice when it covers the proposed times in order.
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
                Optional study for a new, open film. Skip suggestions that distract from the content. \
                When the subject is type, information or a product, start from its own behaviour.
                Narrative study: \(start.story)
                Possible visual language: \(start.technique).
                Camera study: \(start.viewpoint)
                Colour study: \(start.colour)
                Override any part that conflicts with the brief, references, clarity or approved decisions. \
                Never save this as a preference. Ignore for edits and nonvisual requests.
                </creative_direction>
                """
        }
        return """
            <creative_direction>
            Optional starting points for a new, open commission. First decide what the audience must see. \
            User requests, references and approved choices always win. For type, data and products let the \
            subject dictate the medium. Treat these studies as optional even when the palette is open.
            For open colour, develop the first look with this relationship: \(start.colour)
            Give a second look a different relationship: \(start.otherColour)
            Carry the selected relationship into generation prompts and the rendered scene. If the brief \
            fixes the palette or calls for controlled variants, follow it instead.
            Light study: \(start.light)
            A possible medium: \(start.technique). Camera study: \(start.viewpoint)
            Motion study: \(start.action)
            For another open Look, consider \(start.alternative). Try a different way of moving: \(start.otherAction)
            Never save these suggestions as preferences. Ignore for edits and nonvisual requests.
            </creative_direction>
            """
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

    static func study(for conversation: String) -> Study {
        // Describe how to construct the image, leaving the subject and palette to the commission.
        let families = [
            [
                "optical photography. Reveal a surface through a moving specular reflection, then resolve its full silhouette",
                "documentary montage. Cut from an observed detail to an unexpected wide view. Match the direction of movement across the cut",
                "a photographic negative. Let objects block light. Use translucent internal detail and sharp contact edges",
            ],
            [
                "dimensional studio design. Light a continuous floor and wall. Use cast shadows to show altitude and contact",
                "miniature clay. Sculpt rounded volumes and fine seams. Change poses on decisive beats",
                "paper theatre. Separate folded planes with cut edges and shadows that widen with distance",
            ],
            [
                "geometric abstraction. Work with solid positive and negative shapes. Let the action redraw the boundary",
                "editorial graphics. Anchor the composition to one strong axis. Let a change of scale shift the hierarchy",
                "technical drafting. Use precise line weights and an aligned cutaway to reveal hidden relationships",
            ],
            [
                "wood engraving. Bend tapering cuts around the form. Let bare paper carry the light",
                "opaque gouache. Turn surfaces with interlocking strokes. Let an underpainting show through gaps",
                "charcoal. Lift light out of rubbed shadows and sharpen only the point of action",
            ],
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
        let lighting = [
            "Try a bright field with very little pure dark. Spend the deepest dark where two things meet.",
            "Let low, raking light pick out the evidence in relief. Carry the colour of the ground into the shadows.",
            "Try broad, soft light. Separate neighbouring forms by their surfaces. Give the sharpest edge to the action.",
            "Give the shadows a single connected shape. Let reflected colour inside that shape reveal a crucial detail.",
            "Start from the local colour of a large surface. Mix it into everything, then break that family once, where the eye needs to go.",
        ]
        // Vary colour relationships independently of medium, without prescribing any particular hue.
        let colours = [
            "Take one pigment from the subject. Build depth through its tints and shades against a neutral ground.",
            "Work within neighbouring hues. Let a change in brightness draw the eye.",
            "Use the natural colours of the materials in unfiltered light. Control the busiest colour by reducing its area.",
            "Build the scene in near neutrals. Let one meaningful detail carry the most saturated colour.",
            "Give the background the strongest colour. Keep the subject quiet and use its silhouette for contrast.",
            "Use a family of pale, closely related colours and reserve the deepest value for the focal shape.",
        ]
        // With no Look exploration, vary what carries the story as well as how it is drawn.
        let stories = [
            "Follow an incidental witness. What do they notice before anyone else, and what are they doing differently by the end?",
            "Tell it through the material itself. Stay close enough to see it change under force. Let physical traces carry the cuts. Keep any unrequested cast off screen.",
            "Catch an ordinary routine in a very specific place. Let the event interrupt it. The scale of its effect should surprise us when we pull back.",
            "Follow one distinctive movement. Find it again in a different subject at a different scale. Make the match in their silhouettes without adding a graphic symbol.",
            "Work backwards from a small, unexpected consequence. Plant its cause in the first image. Make the last shot change how we read the first.",
        ]
        // Alternatives change how an event unfolds, independently of the drawing medium.
        let actions = [
            "Take the characteristic gesture of the subject. Let the whole composition adopt its rhythm and direction.",
            "Make a path record the motion that generated it. Let the trace become the next shape.",
            "Cut on a moving shape. Its contour and velocity carry the eye into a different scale or place.",
            "Let an edge travel across the frame. The same edge means something else when it emerges.",
            "Hold the world still. Move one rigid cutout past another and let the occlusion expose the event.",
            "Accumulate a physical trace in uneven bursts. Pause where the pattern breaks.",
            "Make a repeated action establish a rhythm. A single missed beat changes what we expect.",
            "Let a material resist a force, yield abruptly, then settle with a visible consequence.",
        ]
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
