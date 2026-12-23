/// Shared by the in-app assistants and the editor's MCP guide.
public enum ArtDirection {
    /// Keep the initial instructions and standalone MCP guide in agreement.
    public static let artwork = """
        Reuse good supplied or approved art first. Compare existing images with asset_list {preview:["a.png","b.png"]} \
        without creating a scene. \
        For new figurative illustration, anatomy, organic detail or photographic material, use an allowed \
        image generator for the subject even in the first draft. Prefer native image_gen \
        when available. Import its saved path via asset_import. Never re-encode or retry after access is denied. \
        Group only parts that keep a fixed pose. Request transparent cutouts for \
        independently moving subjects. Build type, precise diagrams and continuous geometry with editor layers. \
        Reserve SVG for graphic shapes, patterns or requested vector work. Never approximate complex subjects \
        with piles of primitives or hand-coded paths. If generation is unavailable or disallowed, simplify the \
        staging to something you can execute beautifully or ask for a source. Respect explicit media, privacy \
        and cost limits. Never switch to a paid service without approval.
        """

    public static let motion = """
        For a narrated sequence, stage the opening from the viewer’s point of view. What question or \
        feeling does the first line set up? What visible action puts us in that role before the answer \
        arrives? Save later details for the words that give them meaning. Let the voice and image do \
        different work. Use brief labels for essential names or quantities when permitted. Let action \
        explain the relationship. Respect explicit text constraints. Avoid transcribing narration unless requested.
        For motion, design the change first. What can the viewer discover only as time passes? Which \
        familiar shortcut would hide the hard part? Pick the instant most likely to look fake. If a pose, \
        surface or environment depends on detail you cannot sustain, try another viewpoint, a graphic \
        interpretation or the visible consequence. Preserve required subjects. Before adding a performer, \
        ask what the object alone could express. Let an optional actor stay offscreen when the result tells \
        us what they did. A rigid photographic cutout cannot act, flex or change perspective. \
        Before generating, decide what must move relative to what. Keep those parts out of the same \
        image. For an enabled Look stage, show the event happening in a loop with three review times. \
        Reserve stills for static choices and still requests. Can the viewer follow the action without \
        captions or a zoom? For a transformation, decide what must stay intact, what changes and when \
        the result becomes legible. Tie dependent parts to the same progress or contact point. Show the \
        cause during the action. For comparisons, establish each identity before they interact. Can you \
        still tell which is which and trace what changed into the final result? Keep this event consistent across treatments. \
        Change the staging, viewpoint or material to explore a different look.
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
        Honour the brief, references and approved work. Find a specific visual idea for this moment. \
        Decide which silhouette the viewer should recognise first. Remove anything that competes with it.
        \(motion)
        \(artwork)

        For open colour, test the proposed palette before generating. Why this hue? Try a concrete substitute \
        at equal lightness and contrast. What would the image lose? If the same answer fits both, you have \
        justified contrast alone. Find a colour decision in this scene's material, light or graphic process. \
        Specify that relationship in the image prompt and check that it survives the render. Preserve requested \
        colours. For open alternatives describe each in verbs with all style adjectives removed. If the \
        descriptions match, restage one. Change the viewer’s position, reveal or cause of the next shot. \
        Respect requested comparisons and fixed action.

        Inspect every result at viewing size and close up. Trace edges, overlaps, joints, contacts and repeated \
        structures. Would you believe the weight, grip, light and scale without the finish? Distrust \
        convincing texture on unconvincing construction. Replace a failing asset or change technique \
        before presenting. Carry the approved artwork through the cuts. Check that the audience can see each change without captions.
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
        Read the pictures without captions. What other story could a stranger see? Compare the opening \
        promise to the last shot. Trace each side of any comparison through the change. Can a viewer \
        identify the result and how it came about? Preserve deliberate ambiguity and repetition. Restage interchangeable or misleading \
        shots. Check the riskiest transition on both sides in one sheet. Trace what must stay continuous. \
        If a fix breaks another beat, change the construction. Extra samples are allowed. Reuse this sheet \
        for ask_choice if it covers the proposed times in order and the draft has not changed.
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
            Keep only ideas that serve it. User requests, references and approved choices always win.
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
        func pick(_ choices: [String]) -> String {
            let count = UInt64(choices.count)
            let index = Int(seed % count)
            seed /= count
            return choices[index]
        }
        let technique = pick(materials)
        let viewpoint = pick(viewpoints)
        let light = pick(lighting)
        let alternative = pick(materials.filter { $0 != technique })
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
