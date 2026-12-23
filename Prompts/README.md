# Arclight prompt library

Start with [the constitution](Constitution.md). It defines how the director makes decisions under uncertainty. Keep it short enough to remember. A principle belongs here if it still helps with a silent logo, a factual explanation and an experimental title. Put techniques, provider details and examples elsewhere.

## Find the decision you want to change

| Question | Source | When it reaches the model |
| --- | --- | --- |
| What is the director responsible for? | [Constitution](Constitution.md) | Start of chat and standalone MCP |
| What can the assistant do here? | [System](Runtime/system.md), [routing](Runtime/art.md), [workflow](Runtime/workflow.md), [provider instructions](Runtime) | Chat startup, according to the provider |
| What should be approved? | [Direction](Guide/direction.md) | Enabled creative stages |
| How should the work be made? | [Art direction](Skills/art-direction.md), [staging](Skills/staging.md), [illustration](Skills/illustration.md), [source inspection](Review/source.md) | Combined by the direction and art_direction topics |
| What expertise is relevant now? | [Skills](Skills) | Individual topics through the guide tool |
| Where could an open brief go? | [Studies](Studies) | Optional suggestions in eligible new conversations, stable within a conversation |
| What did an outside viewer see? | [Reading](Review/reading.md), [inspection](Review/inspection.md), [rubric](Review/rubric.md) | Separate review calls with their own evidence and response format |
| How do we recover? | [Revision](Review/revise.md), [retry](Review/retry.md), [hold](Review/hold.md) | Review outcomes |
| How does the editor represent it? | [Technical guide](Guide) and generated schema documentation | On demand |

The in-app MCP connection supplies coordinate conventions. The in-app provider already receives the constitution. Standalone MCP provides its own complete introduction. The external Arclight skill routes to this library. Independent readers stay separate from the author’s rationale so they can report what they saw.

## Edit and inspect

Run from the repository root. These commands print bundled text without opening a project or requesting a model turn.

```sh
swift run arclight prompts
swift run arclight prompts list
swift run arclight prompts codex
swift run arclight prompts mcp
swift run arclight prompts art_direction,timing,typography
swift run arclight prompts critique
swift test --filter PromptLibraryTests
```

System previews use a sample project path. Conversation history, live editor state, conditional studies, tool schemas and provider-owned instructions are outside the preview.

Edit the English Markdown source and rebuild. Start a fresh conversation for comparisons. Keep template slots such as `{{project}}` intact. Each value is inserted once. Never resolve prompt files relative to a project. Swift owns tool permissions, available topics, validation, schemas and dynamic project data. To add a specialist topic, write a short file in Skills, register it in Guide.skills and give the director a reason to request it in Skills/art-direction.md.

## Writing a skill

Begin with a decision a professional actually makes. Name a visible failure mode. Give an economical way to test it and a reason to choose differently. Preserve deliberate exceptions. Keep references and evaluation cases out of the permanent message.

* [Timing](Skills/timing.md) distinguishes key poses, breakdowns and spacing. See [Toon Boom on timing charts](https://learn.toonboom.com/modules/paperless-animation/topic/activity-1-timing-charts-and-animating-key-poses) and [Animation Mentor on staging and follow-through](https://www.animationmentor.com/blog/tutorial-12-principles-of-animation/).
* [Editing](Skills/editing.md) follows attention through a cut. Test the duration of each beat in an animatic, as in [Toon Boom’s animatic workflow](https://docs.toonboom.com/help/storyboard-pro-24/storyboard/getting-started/animatic.html).
* [Data](Skills/data.md) checks comparisons and meaning without colour. See [USWDS on accessible data visualizations](https://designsystem.digital.gov/components/data-visualizations/).
* [Critique](Skills/critique.md) locates the first misreading. [References](Skills/references.md) separates evidence of construction from stylistic influence.

## How to challenge a change

Use the same brief and source assets before and after. Inspect the renders without their titles or the director’s explanation. Record the first misread, its visible cause, the change and the remaining tradeoff. Check a different subject and a brief that deliberately asks for the technique under scrutiny. Track time, retries and extra approvals. Passing code tests proves packaging and contracts. Artistic improvement still needs comparison.

A moving Look takes three increasing sample times. Extra render_frames calls can inspect contact and neighbouring frames. Three samples alone cannot establish cadence. A storyboard strip accepts at most eight times. Neither limit comes from JSON. For animated settings, consult [animation](Guide/animation.md) before assuming every nested field accepts its own keys.

## Open design decisions

Keep public craft knowledge, project decisions and personal taste distinct. A future reference catalogue should retain provenance, attribution, permitted use and what each reference actually demonstrates. A future personal memory should retain the evidence and scope of each preference, allow inspection and deletion, and distinguish a tentative pattern from an explicit instruction. A single approved look is weak evidence of a lasting preference. Neither mechanism should silently rewrite the constitution.
