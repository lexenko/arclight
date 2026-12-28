# Arclight roadmap

Arclight is a motion design and sound editor. The goal is for an artist to hand an agent a creative problem, see and hear the proposed edit, then keep working on the same layers and sounds as models and tools change.

## Stable · 0.3.2

[Arclight 0.3.2](https://github.com/lexenko/arclight/releases/tag/v0.3.2) gives connected agents [story, picture and sound guidance from the first brief](docs/agents.md#start-before-the-script). You can [ask for a first cut](docs/agents.md#let-the-agent-direct-a-first-cut), [direct a picture and sound change together](docs/sound-design.md#direct-a-moment) or [edit individual notes and hits](docs/sound-design.md#find-and-edit-a-sound). Nine more [offline instruments](docs/sound-design.md#choose-an-instrument) let you try a different sound without rewriting a part.

[Release notes](CHANGELOG.md#032---2026-12-28) · [Examples to edit](Examples/README.md) · [Workflow comparison](docs/comparison.md)

### Next reliability check

How often would a viewer show the first cut unchanged? The proposed [blind trial](docs/comparison.md#a-fair-first-cut-trial) compares the current workflow with a rehearsal of two timings for one difficult moment. Try three unseen briefs three times each under both conditions. Keep all 18 attempts, including failed exports. Record the changes people request, time to a playable cut and model usage.

For a series, repeat the [first-cut exercise](docs/0.2.0-plan.md) across episodes. Track where composition, type, timing or sound drift. The [workflow comparison](docs/comparison.md#what-to-test-first) also proposes separate tests for timed captions, paired exports, template exchange and publishing.

## Engineering experiments in order

These proposals describe what to test before committing to a larger feature.

| Priority | Question | Smallest useful test |
| --- | --- | --- |
| 1. Programmable layers | Can an agent build an effect the editor has never shipped? | Prototype one isolated runner with bounded resources. Save the source, editable controls and a cached result. Reopen, change one parameter, undo and export on a second project. |
| 2. Creative direction | Can people judge a moving concept sooner? | Compare current review stages with a first playable idea. Ask only about decisions that would change the work. Keep detailed review available. Measure time, cost and how many corrections the first cut needs. |
| 3. Evaluation and memory | Which lessons help on a different brief? | Compare fresh sessions with and without a local, inspectable preference. Keep the evidence and uncertainty. Let the person correct, disable or forget it. |
| 4. Independent review | When does another model improve the result? | Compare the same task with one agent and a separate reviewer who sees the work without its rationale. Keep the extra pass only where the improvement justifies the time and cost. |

Design the runner boundary around inputs, parameters, output and cancellation. Start inside Arclight. External tools can use the same contract later if the experiments justify them. Preserve a direct route for models that can do the job in one pass.

Keep benchmark briefs separate from development examples. Local personalization, sharing material for evaluation and allowing training are separate decisions. No automatic training or collection of private projects is proposed.

## Longer-term questions

### Workspace preferences

Could a first-launch preference let you choose which workspace opens by default? For example, someone who usually makes thumbnails might still need Motion when opening a collaborator’s project.

### Reusing artwork

When turning a title card into a thumbnail, which elements should stay linked? A shared colour palette might be useful even when the text and layout need to change independently.

### Other possible workflows

| Workspace | First useful task | What would make it work |
| --- | --- | --- |
| Illustration | Draw a reusable vector icon, then animate it in Motion | Editable paths, handles, fills and strokes that survive the round trip |
| Video | Trim two clips, add a motion title and export a short cut | Frame-accurate cuts, synced audio and a preview that matches export |

For either experiment, the AI should propose edits you can inspect, adjust and undo. The same task should be possible with the mouse and keyboard.

## Share a workflow

[Open an issue](https://github.com/lexenko/arclight/issues) describing one recent project. What did you start with, where did you have to switch apps, and what did you need to deliver? Include which tools you would show on first launch. Please use synthetic examples or remove private media and chat history.

See the [contributor guide](CONTRIBUTING.md) before starting a large change.
