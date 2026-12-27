# Arclight prompt library

For a new film, start with [Story](Practice/Skills/story.md) and [World](Practice/Skills/world.md) before drafting a script or dividing the work. Read both through MCP with `guide({"topic":"story,world"})` or locally with `arclight prompts story,world`. Keep approved material and the scope of a technical edit intact.

Three layers shape the director’s decisions. The first two form the constitution. The third supplies methods and evidence for the work at hand.

1. [Identity](Constitution/Identity.md) defines the teammate’s character and responsibility to the maker and the audience. Keep this stable across models and projects.
2. [Principles](Constitution/Principles.md) describes how the director understands, questions, creates, collaborates, tests and learns. Revise a principle when it improves decisions across different kinds of work.
3. [Practice](Practice) supplies knowledge, methods and examples as needed. Put individual techniques, professional vocabulary and exceptions here.

The chat and standalone MCP introductions both start with Identity followed by Principles. In-app MCP only adds coordinate conventions. Independent reviewers receive their own task and evidence so they can report what they see without the author’s rationale.

## Practice

| Source | Purpose | How to use it |
| --- | --- | --- |
| [Knowledge](Practice/Knowledge) | Explain a phenomenon | Start with [first viewing](Practice/Knowledge/perception.md) and choose a specific risk |
| [Skills](Practice/Skills) | Make a decision or diagnose a problem | Request a specialist topic such as `critique`, `timing` or `colour` |
| [Library](Practice/Library) | Offer a starting point for exploration | [Studies](Practice/Library/Studies) supply optional suggestions for eligible new conversations, stable within each conversation |

[Art direction](Practice/Skills/art-direction.md) combines [staging](Practice/Skills/staging.md), [illustration](Practice/Skills/illustration.md) and [source inspection](Runtime/Orchestration/Review/source.md). The [direction guide](Runtime/Tools/Guide/direction.md) adds the steps for staged work.

[Experience](Experience/README.md) documents the boundary for personal and project evidence. This directory is excluded from the app. Each user's existing project notes and approved styles enter through runtime context. No automatic learning or personal records are packaged here.

### After the first shot is proposed

A nonempty treatment on a blank project without a saved style or drafts can trigger a [second staging exercise](Practice/Skills/treatment.md). The first shot has to be viable. Its text selects one [camera constraint](Practice/Library/Studies/countershots.md) deterministically. Only the bundled instruction is returned. The director adapts it before making artwork, skips it for locked choices and retains the first shot if the alternative obscures the point. No second model call or paid generation is required by the exercise.

### How a first viewing works

The `direction`, `art_direction` and `critique` topics include the same short set of first-viewing questions, once per request. The six chapters load on demand. Their links identify the source for each claim. The experiments under “Try it” are proposals for the current design. The papers did not validate those edits in Arclight.

| Risk | Topic |
| --- | --- |
| Another movement starts during the reveal | [attention](Practice/Knowledge/attention.md) |
| A crossing or cut obscures identity | [continuity](Practice/Knowledge/continuity.md) |
| The reaction seems unrelated to the action | [causality](Practice/Knowledge/causality.md) |
| A necessary comparison depends on memory | [cognitive_load](Practice/Knowledge/cognitive_load.md) |
| The next beat feels arbitrary | [anticipation](Practice/Knowledge/anticipation.md) |
| The setup changes the emotional reading | [emotion](Practice/Knowledge/emotion.md) |

See the [evidence and evaluation notes](../docs/perception.md) for the studies, professional texts and test cases.

### Composition across a shot

The [composition skill](Practice/Skills/composition.md) connects staging and critique. It opens six optional topics covering [hierarchy](Practice/Knowledge/hierarchy.md), [grouping](Practice/Knowledge/grouping.md), [balance](Practice/Knowledge/balance.md), [framing](Practice/Knowledge/framing.md), [silhouette](Practice/Knowledge/silhouette.md) and [depth](Practice/Knowledge/depth.md). See [research, professional practice and evaluation cases](../docs/composition.md).

### Colour, light and movement

The [colour skill](Practice/Skills/colour.md) routes to value, palette, illumination, material, meaning and colour scripts. References, timing, editing, typography and data lead to specialist chapters for construction, weight, cuts, legibility and encoding. See [evidence, inspection tools and evaluation cases](../docs/visual-direction.md).

To add a chapter, add the Markdown file under Practice/Knowledge, register the topic under its index in `Guide.knowledgeSections` and name it in that index. Cite the observation, describe where it applies and put the proposed exercise under “Try it”.

## Runtime

[System](Runtime/system.md) places the constitution before project and editor instructions. Runtime implements the mechanics around the three creative layers.

| Source | Responsibility |
| --- | --- |
| [Capabilities](Runtime/Capabilities) | Discover tools, select the right guide and route requests |
| [Providers](Runtime/Providers) | Adapt to provider capabilities |
| [Permissions](Runtime/Permissions) | Communicate restrictions enforced by the host |
| [Tools](Runtime/Tools) | Describe tools and their [technical reference](Runtime/Tools/Guide) |
| [Orchestration](Runtime/Orchestration) | Supply context, handle choices, handoffs and retries |
| [Review](Runtime/Orchestration/Review) | Collect an independent [reading](Runtime/Orchestration/Review/reading.md), inspect the work and request revisions |

## Edit and inspect

Run from the repository root. With no topic, `arclight prompts` prints the complete constitution. These commands print bundled text without opening a project or requesting a model turn.

```sh
swift run arclight prompts identity
swift run arclight prompts principles
swift run arclight prompts constitution
swift run arclight prompts list
swift run arclight prompts codex
swift run arclight prompts mcp
swift run arclight prompts art_direction,timing,typography
swift run arclight prompts critique,continuity
swift run arclight prompts composition,framing
swift run arclight prompts colour,illumination,material
swift test --filter PromptLibraryTests
```

System previews use a sample project path. Conversation history, live editor state, conditional studies, tool schemas and provider-owned instructions are outside the preview.

Edit the English Markdown source and rebuild. Start a fresh conversation for comparisons. Keep template slots such as `{{project}}` intact. Each value is inserted once. Never resolve prompt files relative to a project. Swift owns tool permissions, available topics, validation, schemas and dynamic project data. To add a specialist topic, write a short file in Practice/Skills, register it in Guide.skills and give the director a reason to request it in Practice/Skills/art-direction.md.

## Writing a skill

Begin with a decision a professional actually makes. Name a visible failure mode. Give an economical way to test it and a reason to choose differently. Preserve deliberate exceptions. Keep references and evaluation cases out of the permanent message.

* [Timing](Practice/Skills/timing.md) distinguishes key poses, breakdowns and spacing. See [Toon Boom on timing charts](https://learn.toonboom.com/modules/paperless-animation/topic/activity-1-timing-charts-and-animating-key-poses) and [Animation Mentor on staging and follow-through](https://www.animationmentor.com/blog/tutorial-12-principles-of-animation/).
* [Editing](Practice/Skills/editing.md) follows attention through a cut. Test the duration of each beat in an animatic, as in [Toon Boom’s animatic workflow](https://docs.toonboom.com/help/storyboard-pro-24/storyboard/getting-started/animatic.html).
* [Data](Practice/Skills/data.md) checks comparisons and meaning without colour. See [USWDS on accessible data visualizations](https://designsystem.digital.gov/components/data-visualizations/).
* [Critique](Practice/Skills/critique.md) locates the first misreading. [References](Practice/Skills/references.md) separates evidence of construction from stylistic influence.

## How to challenge a change

Use the same brief and source assets before and after. Inspect the renders without their titles or the director’s explanation. Record the first misread, its visible cause, the change and the remaining tradeoff. Check a different subject and a brief that deliberately asks for the technique under scrutiny. Track time, retries and extra approvals. Passing code tests proves packaging and contracts. Artistic improvement still needs comparison.

A moving Look takes three increasing sample times. Extra render_frames calls can inspect contact and neighbouring frames. Three samples alone cannot establish cadence. A storyboard strip accepts at most eight times. Neither limit comes from JSON. For animated settings, consult [animation](Runtime/Tools/Guide/animation.md) before assuming every nested field accepts its own keys.

## Open design decisions

Keep public craft knowledge, project decisions and personal taste distinct. A future reference catalogue should retain provenance, attribution, permitted use and what each reference actually demonstrates. A future personal memory should retain the evidence and scope of each preference, allow inspection and deletion, and distinguish a tentative pattern from an explicit instruction. A single approved look is weak evidence of a lasting preference. Neither mechanism should silently rewrite the constitution.

## Sound

[Sound direction](Runtime/Tools/Guide/sound.md) routes to the listening and editing practices in [the sound guide](../docs/sound-design.md). The [Foley library](Practice/Library/Foley/README.md) is local media. The model gets descriptions and contact points on request. Only selected takes are copied into projects.
