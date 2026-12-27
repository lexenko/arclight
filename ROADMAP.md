# Arclight roadmap

Arclight is a motion design and sound editor. Our longer-term goal is a creative harness. An artist can delegate a creative problem, see a proposed solution in motion and keep editing the result as models and tools change.

## Testing · 0.3.0 RC 1

[Download the release candidate](https://github.com/lexenko/arclight/releases/tag/v0.3.0-rc.1) to try individual note and hit editing, mixed picture and sound selections in Direct a Moment, and optional audio review across a Codex chat. [Changes since Beta 1](CHANGELOG.md#030-rc1---2026-12-27)

## Stable · 0.2.1

[Arclight 0.2.1](https://github.com/xndrpr/arclight/releases/tag/v0.2.1) includes [movie editing](docs/editing-preview.md), [sound design](docs/sound-design.md), [first cuts and reusable series styles](docs/agents.md#let-the-agent-direct-a-first-cut). This update adds a prepared audio mix for short scenes, timing checks for effects and typography, and clearer controls for creative decisions.

### Next reliability check

Repeat the [first-cut exercise](docs/0.2.0-plan.md) with unseen briefs. Compare repeated generations of the same brief and a series across different episodes. Track the changes people actually request, elapsed time and model usage. Keep the first attempts and count failures. Investigate where composition, type, timing or sound drift. A single accepted film leaves those questions open.

## After 0.2.1 · experiments in order

These are proposals. Each experiment should answer a question before we expand it.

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

[Open an issue](https://github.com/xndrpr/arclight/issues) describing one recent project. What did you start with, where did you have to switch apps, and what did you need to deliver? Include which tools you would show on first launch. Please use synthetic examples or remove private media and chat history.

See the [contributor guide](CONTRIBUTING.md) before starting a large change.
