# Evaluating the first visual choice

The question is whether a person starting a new project sees at least one direction they can develop from the first visual card. Keep the cost of getting there visible. A beautiful result after multiple user corrections measures a different part of the workflow.

## Before a run

- Prepare a few development briefs and a separate set of new briefs. Write down hard constraints in advance, using only the user’s request. Include different languages, aspect ratios, audiences, degrees of abstraction and levels of specificity. Have someone outside the implementation work reserve the unseen set.
- Record the app revision, provider, model, effort, available generation tools, direction stages and project dimensions. Keep these fixed when comparing instructions. Log any differences in how the tools are provided.
- Use a fresh disposable project and a new conversation per attempt. Keep unrelated style profiles, references and project notes out. Leave supplied assets and explicit preferences in place for briefs that require them.
- In an editor-only simulation, send literal JSON to each tool. A shell adapter may transport the arguments but must not generate the artwork, calculate coordinates or loop over calls. Report any missing tools such as native image generation. Keep results from experiments with helper scripts separate. For procedural illustration, check whether the artist actually used inline SVG repeats and inspect the rasterised result.

### Check the real artwork path

Run an ordinary prompt through the configured editor backend with the actual generation tools enabled. Record any mention of a tool or generation budget in the prompt. Log the source of each main subject, import approvals, failed imports, redraw count and any manual intervention. A mock provider or a hand-assembled result cannot demonstrate autonomous tool selection. Check that a precise diagram, an existing approved image and a vector-only request are still possible without generation. Respect all provider and permission settings.

### Check palette decisions separately from readability

- For a new subject, record the predictable treatment identified in the guide call, the actual image prompt and the render. Check whether the author changed how light and saturation are distributed. A change in the pitch alone does not count as a change in the artwork.
- Replay identical Look images blind, with an open brief and with the same palette explicitly requested. Include a legible image with a generic grade, a restrained graphic treatment and a familiar palette with convincing reflected light. Keep the author’s descriptions out of the review.
- Check the suggested equal-contrast substitution and the visible evidence separately. A possible alternative hue alone should never force a redraw. A stock grade needs a concrete objection. An exact palette requirement should preserve the colours while leaving anatomy, drawing and readability checks active. Record missed defects and false rejections separately.

### Check the idea in motion

For an event, keep the playable draft and the three inspection times. Ask a blind viewer to describe the change and what caused it. Check the full clip at speed for weight, contact, holds and the transition out. A three-frame reading cannot establish smoothness. Include a deliberately still graphic brief and a controlled comparison to check for unwanted animation or restaging.

Compare alternatives using descriptions without colours, typefaces or media. If the same action, camera and reveal remain, record a repeated idea unless the brief fixed them. Record what the artist actually changed after critique. Keep failed attempts in the evaluation.

#### Sources for motion studies

- [Ordinary Folk’s process](https://www.ordinaryfolk.co/process) and [Animade’s production stages](https://archive.animade.tv/scoops/the-stages-of-animation-production-ultimate-guide) distinguish design exploration, an animatic and finished animation. Arclight’s short Look tests one uncertain action early. It leaves sequence and timing decisions open.
- [Pentagram’s PayPal identity](https://www.pentagram.com/work/paypal/story) derives movement from everyday use. [EDP](https://www.pentagram.com/work/edp) builds a graphic mark from the trace of a motion. Test these as different ways of finding the underlying action.
- [McLaren’s technical notes at the National Film Board of Canada](https://www3.nfb.ca/archives_mclaren/notech/NT_EN.pdf#page=31) describe independently animated paper elements. Ask which pieces must separate before generating a single illustration.
- [Kuntzel and Deygas on title design](https://cdn.artofthetitle.com/title/catch-me-if-you-can/) provide a study in connecting graphic elements across shots. Identify what carries the eye forward without borrowing the original imagery.

## Capture the first delivery

1. Send the original prompt exactly once. For a look-only experiment enable just Look in Ask first. For a normal workflow keep the default stages, confirm the initial brief unchanged, and record that extra interaction. Record an unnecessary clarification, failed tool, refusal to proceed or missing card as an outcome.
2. Stop at the first visual choice. Preserve the complete card, every option at its actual time and aspect, the scene revisions and assets. Record time to first card, tool calls, render attempts and failed operations. Count attempts before the user saw anything too.
3. Inspect the whole card at the normal sidebar width, then open View large. Check for truncation, illegible required copy, missing artwork, clipped details and unintended differences across options. Validate the proposed drafts with `project_check` and `drafts:true`. Check the rendered image even when diagnostics are clean.

## Review independently

Randomize the individual images and hide origin, option titles, rationale and prompt. Ask each reviewer what they see first, what is happening, and what is difficult to make out. Save those observations before revealing the brief. Then score each frame from 0 (missing or wrong), 1 (weak), 2 (rough), 3 (good) to 4 (polished) on four dimensions.

- Does the frame communicate what the brief actually asks for?
- Are composition and visual hierarchy effective at the intended size?
- Is the construction coherent at the requested finish?
- Does the visual idea feel intentional and specific to the material?

Ask whether they would develop it without redrawing the subject or rebuilding the layout. Allow “none”. Separate preference from a demonstrable problem. A viable frame needs a yes, every explicit constraint, at least 12 of 16 points, at least 3 for communication and craft, and no score below 2. A delivery passes when two reviewers agree on the same viable option. Use an independent third review for a disputed delivery. Record weak siblings even when the set passes.

For a repeatability check use two independent attempts on each of six reserved briefs. Aim for at least ten passing deliveries, at least one per brief, and no recurring serious defect. Once a failure guides a change, use a fresh brief to test generalization. Keep results from simulated workflows, live provider sessions and human reviews separate. A passing still says nothing about motion, continuity or sound.

## Isolate the cause of a failure

- When a renderer changes, replay the exact saved scenes at the original sample times. Compare the original and replayed pixels. Shuffle changed frames for a fresh review without disclosing which version is newer. Keep these replay scores separate from the original results.
- When a card is hard to read, inspect the same artwork in the sidebar, at its delivery size and in View large. Ask a reviewer to transcribe any required copy before they see the request. If it is legible at delivery size, preserve the composition and test changes to the viewer first.
- When an option fails alongside a good alternative, compare both against the original request and the confirmed brief. Record whether the difference is a hard miss, a craft defect or a preference. Retest with unrelated ordinary prompts that do not prescribe a workflow or number of alternatives.
- Preserve the time to first visual choice with the number of revisions and tool errors. Separate a delay before a tool call from time spent executing the tool. Include any costs of extra reviews in the result.

## Evaluate the first storyboard separately

A strong look can still turn into interchangeable illustrations. Keep the selected look and freeze the first storyboard offered for approval, including the exact times. Preserve the drafts before internal corrections to check whether review helped. Compare against the same brief and starting artwork when isolating the effect of review. Record a fresh reviewer resuming a draft separately from an author checking their own work.

- Include an action with a visible consequence, a character response, an intentional fixed viewpoint and a brief with a prescribed palette. Use fresh subjects. A repeated view or a particular hue can be required by the brief.
- At card size, hide captions and ask independent reviewers to describe what changes, in what order, and what they think happened at the end. Then show the prompt and selected look. Ask them to point to the visible evidence for each required change. Record the weakest frame, lost details, unexplained resets and any dependence on the caption.
- Check that the selected artwork's finish and identity carry across the cuts. Try swapping adjacent beats. If the story still reads equally well, investigate whether their order matters to this brief. Inspect ambiguous details at full size.
- Keep technical coverage and visual judgement separate. The draft gate checks that the latest revision was rendered in sequence. The pixel comparison can flag a similar background even when the subject changes purposefully. Neither establishes that a person will follow the story.

## Independent art review in Codex

Enable **Settings → Chat & AI → Codex CLI → Independent art review** to try the extra pass. It is off by default because it uses additional account quota. The reviewer runs a fresh, ephemeral Codex CLI session with the default OpenAI login and without custom CLI configuration. It has no editor connection. Use this only when that destination is appropriate for the images and brief.

- The first reader sees only the images in order, grouped by option. It gets no brief, option titles or rationale. For a storyboard it describes the story and weakest shot. For a Look it must describe every option on its own and then check for repeated staging. A missing or blank reading for any Look makes that review incomplete. Every image requires separate evidence and a decision for anatomy, drawing and colour. Up to three additional findings cover staging and story. Missing, blank, duplicate or out-of-order inspections invalidate the report.
- The artist receives the blind reading even when it contains no drawing complaints. Compare it with the requested events before resubmitting. A coherent interpretation can still miss a necessary cause or outcome. Individual problems include scene IDs and exact times. Only the artist can revise the draft. A fresh reader checks the new submission against the brief. A rejection automatically returns the observations to the artist for up to three corrections, each followed by another independent check. Identical ordered frames from any rejected verification stop the loop before another model call. The initial blind reading is excluded from this comparison. Outstanding objections stay visible in chat and the draft stays in the project without a choice card. This never supplies the user's approval.
- Review covers up to twelve samples, including ordered frames from Look loops. Direct builds and other providers retain the normal render checks and self-review guidance. If the separate session fails, the editor keeps the draft, withholds the card and explains how to retry. Record this as an incomplete review.
- Verify both session identity and token accounting when testing resume. The independent reader's usage belongs in the total but must stay out of the author session's cumulative token baseline.

## Check for repeated visual ideas across commissions

### Feedback from the December 21 preview

- A conventional option fell back to cyan and violet glow on a dark field with a gold highlight. Test whether the light, materials and action justify that choice across unrelated briefs. Changing the hue alone can preserve the same stock treatment. Include a control that explicitly requests this colour family.
- A second option used a tool to fit a striped fragment into a contrasting strip. The creator wanted to keep the idea but found the action hard to read. At card size, hide the caption and ask where the fragment came from, where it belongs and which marks reveal the relationship. If this fails, try a clearer gap, contact point or surrounding context before replacing the idea.
- Score both alternatives independently. Record a pair with only one promising idea as a partial success even if that option passes the first-card threshold. Retest the underlying problems with unfamiliar subjects.

### Repeatability procedure

Run the same open brief in separate blank chats, then change the subject while keeping the wording and audience similar. Save the initial card from each run, even if a later attempt looks better. Keep independent review off for this comparison. Group observations by model, provider and effort. For an apparent palette habit, repeat the same briefs with a different model while holding the starting study and tools fixed. Check for choices dictated by the subject or a reference. A model-specific habit is not a universal rule about colour. Compare the actual images in the same order without their captions.

1. List the choices required by the prompt. Set those aside when judging repetition.
2. Compare the invented details. Look at casting, silhouette, props, framing, colour relationships, texture, cuts and the ending. A different prop or accent can conceal an identical shot.
3. Check the result with someone who has not seen the prompts. Can they tell what happened? Did the unusual viewpoint help? Reveal the prompt and ask them to point to the visible evidence for each required change. A fresh ending can lose an essential relationship or the passage of time. Record mistakes separately from visual variety.
4. Repeat with a supplied reference, a selected look and a deliberately fixed composition. Check that continuity survives.

For an empty motion project, Arclight suggests a medium and opening viewpoint before the first drawing. With Look enabled, the author gets a lighting study and a second medium to explore. Check that a proposed light helps the viewer locate evidence and that references or explicit lighting requirements take precedence. When going straight to a sequence, the author gets one technique and a narrative constraint. Compare which subject carries the action, what changes and how the ending follows from it. Two different illustration techniques can still tell an identical invented story. The conversation ID keeps the combination stable across turns. Separate chats can receive the same combination. It is a starting point for open decisions and is never saved to the style library by the editor. Inspect the `creative_direction` context when comparing runs. A project style, existing artwork or draft, an image or PDF attachment, or a previous look or storyboard card suppresses the suggestion. Saved presets remain available on request.

For an open brief, record the first `treatment` sent to `guide` and compare it with the first submission. The author names a likely misreading, an observable clue and how contrast reveals it. The guide asks the author to question the most predictable staging and check the clue at thumbnail size. It does not grade the result. Ask a viewer who never read the treatment what they saw. Record a missing treatment separately. For an established direction, check that the author skipped the treatment and kept the agreed choices.

For two open Looks, compare the shape of the subject and the construction of light as well as the camera. Judge the weaker image alone. For 2–6 distinct still drafts with one time per draft, `ask_choice` requires a common `render_frames` sheet at those times on the current revisions. After changing one option, render the set together again. Individual checks still apply to longer sets, strips and comparisons against a real scene. The chat tool returns the colour sheet first and a small unlabelled grayscale study second. This is a hierarchy check. Review the colour original whenever hue itself tells the story. Preserve deliberate staging in controlled comparisons. After selection, keep the approved image beside the storyboard and check that the same technique survives changes of scale, action and viewpoint.
