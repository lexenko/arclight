# Where Arclight fits

[README](../README.md#how-arclight-compares) · [What to improve](#what-to-test-first) · [Local tests](#what-was-checked) · [Directory](#directory) · [Creative techniques](creative-practice.md)

**Arclight 0.3.2 · 28 December 2026**

The [local checks](#what-was-checked) used the public Mac release. The other entries draw on published guides and selected source files. No side-by-side speed or quality trial has been run.

## Compare tools

What do you have at the start of the job?

| Starting point | Try first | Why |
| --- | --- | --- |
| A brief with the story still open | [Arclight](agents.md#start-before-the-script) | Plan the action and what the audience hears together, then revise both in the same project. |
| An animation with a mistimed sound | [Arclight](#what-was-checked) | Move the layer and its linked cues together. |
| A web interface in HTML or TypeScript | [Kinetograph](#kinetograph) | Animate the existing source. |
| A script and a coding agent | [Cinetic Studio](#cinetic-studio) | Rehearse the words before rendering the film. |
| A product walkthrough to record | [Sclyp](#sclyp) or [OpenScreen](#screen-recordings) | Capture the action and follow it with a crop. |
| Spoken footage with several retakes | [Descript](#footage-and-speech) | Cut the recording by editing the transcript. |
| A series in several languages | [Genmotion](#shared-timelines) | Keep named variants and timed captions together. |
| A finished video for several channels | [OpenPost or Postmill](#publish-and-learn) | Schedule posts and read results by destination. |

For a tutorial and a vertical teaser, record once in OpenScreen. Keep a wide edit and cut the short separately. Use Arclight for the animated explanation, sound and cover. Finish timed captions in a subtitle editor. If you need one place to record, caption and schedule, look at OpenPost first.

### Reading the matrices

[Side by side in the README](../README.md#how-arclight-compares) · ✓ Supported · ✗ Unavailable · ◐ Limited · ? Unconfirmed

A tick means the reviewed version offers the workflow, sometimes through code or a paid service. A cross applies only to the built-in feature in that row. A half circle marks partial coverage or restricted access. A question mark means the available evidence was inconclusive. The tables compare workflows without scoring the products.

- **Timeline.** A person can move video layers or clips in a visual editor. [Cinetic Studio](#cinetic-studio) is a skill with a phrase editor and review tools. Its [listening room](https://github.com/Leonxlnx/cinetic/blob/07e41b240ad41e3831732b2257e491882b6c4ef3/docs/studio.md) compares mixes at matched loudness. The skill works with a renderer of your choice.
- **Captions.** This row counts dedicated handling of timed words or subtitle cues. [Kinetograph](#kinetograph) renders supplied SRT or VTT cues through code. [Sclyp](#sclyp) can transcribe and style them. Cinetic can time individual words against a recording. Subtitle file delivery was unconfirmed. [Arclight imports the file as text](#editable-captions). You can animate text layers manually.
- **Platform and source.** Windows means you can render a movie on a Windows computer. [Arclight Web](#windows) saves editable projects. The [Sclyp repository](#sclyp) covers the MCP adapter and plugins. The desktop editor is distributed separately. The licenses below apply to the named projects. Assets and hosted services can have different terms.

### Agent tools

The [MCP matrix](../README.md#how-arclight-compares) counts a dedicated command in the reviewed server. An agent may achieve more by writing code, installing a plugin or running another app.

- **[Arclight](agents.md#connect-an-ai-agent)** · [`guide`](agents.md#start-before-the-script) works before a project exists. [`sound_score`](../Sources/ArclightMCP/Tools+Score.swift) saves editable musical parts. [`sound_search`](sound-design.md#choose-an-instrument) lists local instruments and their ranges. [`editor_frame`](../Sources/ArclightMCP/Tools+EditorFrame.swift) renders the viewer and timeline as a still or a silent clip. It cannot record the desktop. [`audio_transcribe`](../Sources/ArclightMCP/Tools+AudioAnalysis.swift) needs a paid service.
- **[Kinetograph commands](https://kinetograph.dev/docs/mcp/)** · `still` renders a frame, `audio_analyze` measures a mix and `track` uses Blender to track points. Code can produce music with Web Audio. The comparison asks whether the server writes an editable score directly.
- **[Sclyp commands](https://github.com/BlackOduvanchik/sclyp-mcp/blob/5f29eb2979b094e8fa8846137880e13a2a00ba7c/plugins/sclyp/server/tools.mjs)** · `capture_frame` gets an image of the cut. `track_clip` follows subjects, `transcribe` recognizes speech and `prepare_publication` prepares a draft. An approved screen recording is a separate operation.
- **[Genmotion commands](https://github.com/Afnanksalal/genmotion/blob/ccf2361604ceb3918bba7c5bcb188b9d8e80852a/src/mcp.ts)** · `genmotion_frame` renders the content. `genmotion_music_plan` maps an existing recording. Caption tools edit and convert timed words. The command list separates these from writing notes or recognizing speech.

**Editor capture at 30 fps.** On a modified copy of [The Reply](../Examples/reply.arclight) with one opening click, one reply and the train, two stills show the same playhead position before and after a six-frame edit. The linked cue moved from 3.83 to 3.63 seconds. The opening cue and ambience stayed put. Both 1.2-second timeline captures contained 36 silent video frames. These show the state of the edit. The [24 fps export check](#what-was-checked) below measures the actual flashes and sounds.

### More side-by-side comparisons

Open the group closest to your workflow. Arclight stays in the first product column. The links in each header lead to the evidence for that tool.

<details>
<summary>Motion design and agent skills · Kinetograph, Sclyp, Cinetic Studio</summary>

| Feature | [Arclight](#what-was-checked) | [Kinetograph](#kinetograph) | [Sclyp](#sclyp) | [Cinetic Studio](#cinetic-studio) |
| --- | :---: | :---: | :---: | :---: |
| MCP editing | ✓ | ✓ | ✓ | ✗ |
| Timed captions | ✗ | ✓ | ✓ | ◐ |
| Runs on | Mac | Mac, Windows, Linux | Mac, Windows | Agent skill |
| Source license | [GPL v3](../LICENSE) | Apache 2.0 | Apache 2.0 for MCP | MIT |

- **Kinetograph** · Local Studio and SRT/VTT rendering in code.
- **Sclyp** · Capture, track a subject and reframe.
- **Cinetic Studio** · Rehearse word timing and review the cut with local tools.

</details>

<details>
<summary>Editing structured scenes · Genmotion, Jatraa, MotionMaster</summary>

| Feature | [Arclight](#what-was-checked) | [Genmotion](#shared-timelines) | [Jatraa](#shared-timelines) | [MotionMaster](#shared-timelines) |
| --- | :---: | :---: | :---: | :---: |
| MCP editing | ✓ | ✓ | ✓ | ✓ |
| Timed captions | ✗ | ✓ | ✗ | ✓ |
| Runs on | Mac | Mac, Windows, Linux | Linux tested | Windows, browser UI |
| Source license | [GPL v3](../LICENSE) | MIT | MIT | MIT |

- **Genmotion** · Named variants and caption files per language.
- **Jatraa** · Check a motion constraint on each frame.
- **MotionMaster** · Cut speech before placing motion cards.

</details>

<details>
<summary>Desktop timelines · Powermove, WeftCut, Beutl</summary>

| Feature | [Arclight](#what-was-checked) | [Powermove](#shared-timelines) | [WeftCut](#shared-timelines) | [Beutl](#design-and-finishing) |
| --- | :---: | :---: | :---: | :---: |
| MCP editing | ✓ | ✓ | ✓ | ✓ |
| Timed captions | ✗ | ✓ | ✓ | ✓ |
| Runs on | Mac | Mac | Mac, Windows, Linux | Mac, Windows, Linux |
| Source license | [GPL v3](../LICENSE) | AGPL v3+ | MIT | MIT |

- **Powermove** · Ripple edits, proxies and custom effects.
- **WeftCut** · Code overlays and a before-and-after view of clip edits.
- **Beutl** · Agent and manual changes share undo history.

</details>

<details>
<summary>Screen capture and tutorials · OpenScreen, Screen Beaver, OpenPost</summary>

| Feature | [Arclight](#what-was-checked) | [OpenScreen](#screen-recordings) | [Screen Beaver](#screen-recordings) | [OpenPost](#publish-and-learn) |
| --- | :---: | :---: | :---: | :---: |
| MCP editing | ✓ | ✓ | ✓ | ✓ |
| Timed captions | ✗ | ✓ | ✓ | ✓ |
| Runs on | Mac | Mac, Windows, Linux | Windows | Browser |
| Source license | [GPL v3](../LICENSE) | MIT | MIT | AGPL v3 |

- **OpenScreen** · Cursor zooms and offline transcript editing.
- **Screen Beaver** · Record and add zooms and keyboard hints.
- **OpenPost** · Record, cut by transcript and prepare a post.

</details>

<details>
<summary>Speech and explainers · OpenReel, Descript, Claude Motion</summary>

| Feature | [Arclight](#what-was-checked) | [OpenReel](#footage-and-speech) | [Descript](#footage-and-speech) | [Claude Motion](#shared-timelines) |
| --- | :---: | :---: | :---: | :---: |
| MCP editing | ✓ | ✓ | ✓ | ? |
| Timed captions | ✗ | ✓ | ✓ | ✓ |
| Runs on | Mac | Browser or desktop | Web or desktop | Claude |
| Source license | [GPL v3](../LICENSE) | MIT | ? | ? |

- **OpenReel** · Styled SRT and word highlighting.
- **Descript** · Cut spoken footage by editing the transcript.
- **Claude Motion** · Edit an explainer and its captions inside Claude.

</details>

<details>
<summary>Publishing a composition from code · HyperFrames, Remotion</summary>

| Feature | [Arclight](#what-was-checked) | [HyperFrames](#video-as-code) | [Remotion](#video-as-code) |
| --- | :---: | :---: | :---: |
| MCP editing | ✓ | ✓ | ◐ |
| Timed captions | ✗ | ✓ | ✓ |
| Runs on | Mac | Web or desktop | React and Studio |
| Source license | [GPL v3](../LICENSE) | Apache 2.0 | Remotion license |

- **HyperFrames** · HTML source, hosted MCP and local CLI.
- **Remotion** · Studio exposes WebMCP in supported browsers. The standalone MCP server manages licenses.

</details>

<details>
<summary>Design and animation on the web · Jitter, Hera</summary>

| Feature | [Arclight](#what-was-checked) | [Jitter](#design-and-finishing) | [Hera](#shared-timelines) |
| --- | :---: | :---: | :---: |
| MCP editing | ✓ | ✓ | ✓ |
| Timed captions | ✗ | ? | ? |
| Runs on | Mac | Web | Web |
| Source license | [GPL v3](../LICENSE) | ? | ? |

- **Jitter** · Keep motion when replacing a Figma design.
- **Hera** · Move from a storyboard to graphics and a mix.

</details>

### Publishing and analytics

Scheduling means the service can send a video later. Metrics are measured post results. Coverage varies by account, channel and plan.

<details>
<summary>Editing and distribution · Sclyp, OpenPost, Postmill</summary>

| Feature | [Arclight](#what-was-checked) | [Sclyp](#sclyp) | [OpenPost](#publish-and-learn) | [Postmill](#publish-and-learn) |
| --- | :---: | :---: | :---: | :---: |
| Schedule posts | ✗ | ◐ | ✓ | ✓ |
| Post metrics | ✗ | ? | ✓ | ✓ |
| Agent via MCP | Local editing | Drafts | Edit, post, read | Post, read |

</details>

<details>
<summary>Clips and scheduling · OpusClip, Captions</summary>

| Feature | [Arclight](#what-was-checked) | [OpusClip](#publish-and-learn) | [Captions](#publish-and-learn) |
| --- | :---: | :---: | :---: |
| Schedule posts | ✗ | ✓ | ✓ |
| Post metrics | ✗ | ✓ | ? |
| Agent via MCP | Local editing | Clip, schedule | ? |

</details>

<details>
<summary>Social accounts · Postiz, Buffer, Metricool</summary>

| Feature | [Arclight](#what-was-checked) | [Postiz](#publish-and-learn) | [Buffer](#publish-and-learn) | [Metricool](#publish-and-learn) |
| --- | :---: | :---: | :---: | :---: |
| Schedule posts | ✗ | ✓ | ✓ | ✓ |
| Post metrics | ✗ | ✓ | ✓ | ✓ |
| Agent via MCP | Local editing | Post, read | Post, read | Post, read |

</details>

[Sclyp](#sclyp) scheduling is limited to a closed Instagram beta. TikTok finishes on a phone. YouTube requires a manual upload. See [publishing options](#publish-and-learn) for deployment and account requirements.

## What to test first

These proposed tests focus on problems that can block a usable export. The [engineering roadmap](../ROADMAP.md#engineering-experiments-in-order) lists separate experiments. P0 is the first group to investigate. The order can change with the work a creator needs to deliver.

| Order | Problem | First useful change |
| --- | --- | --- |
| **P0** | [How often is the first cut usable?](#first-cut-quality) | Compare two ways to rehearse one shot. Count rebuilds. |
| **P0** | [SRT opens as script text](#editable-captions) | Edit a cue once for the movie and the subtitle file. |
| **P1** | [The short needs a second layout](#paired-exports) | Keep wide and vertical versions linked. |
| **P1** | [Templates may lack assets](#template-exchange) | Package dependencies and editable fields. |
| **P2** | [Posts and edits are separate](#publishing-and-results) | Match a published ID to its exact export. |
| **P2** | [No public template discovery](#creator-catalog) | Test search and attribution between two creators. |

[Windows rendering](#windows) blocks every step for a Windows-only creator. It has a separate feasibility test.

### First-cut quality

The [gallery](../README.md) shows selected films. It cannot say how often one prompt works. Arclight already asks the director to [try a passage with picture and sound](agents.md#let-the-agent-direct-a-first-cut). Does rehearsing two timings help on unfamiliar projects?

**Test.** Give both methods the same budget. In one, use the current workflow. In the other, [try two timings for the most uncertain action](creative-practice.md#test-the-turn) before finishing the film. Count how many first cuts viewers would show unchanged, how many need small fixes, how many need another concept and how many never export. Use [Cinetic](#cinetic-studio) for rehearsal ideas and [givemotion](#video-as-code) for reporting examples.

### A fair first-cut trial

Run three new briefs three times with each method. Keep all 18 attempts. This proposed pilot can expose recurring failures. It cannot establish a general win rate.

Use an unseen product walkthrough, a data explanation and a wordless reveal. Start a fresh session each time. Keep the model, artwork, footage, fonts, duration and allowed media identical within each pair. Plan picture and sound together in both conditions. Vary only the rehearsal. Randomize playback order, hide the method and let two viewers judge the cut independently before reading the agent’s rationale. Ask what changed, where they lost the action and whether they would show it as delivered. Record picture, sound and synchronization separately. Play a second pass muted to test comprehension.

Then ask for the same six-frame revision and one longer translated line. Count manual repairs, lost edits and handoffs. Keep first attempts separate from revised cuts, report failed exports in the denominator and record time to first playable output separately from final render time. If the agents, platforms or budgets differ, report them separately. [Existing exercise](0.2.0-plan.md) · [Earlier Powermove test design](audit-v1/powermove.md#a-fair-head-to-head)

### Editable captions

**Gap.** [Importing SRT or WebVTT](#what-was-checked) keeps the file as script text. A spelling correction still requires manual text layers or a trip to another editor. Paid transcription can supply word times, but it does not create a caption track.

**Test.** Start with supplied timestamps. Correct one word, move one cue, trim a pause and undo. Reopen, burn in a 9:16 copy and export a matching subtitle file. The original audio must survive. Compare [Genmotion and WeftCut](#shared-timelines). Test [readability across cuts](creative-practice.md#caption-a-decision) before adding optional local transcription.

### Paired exports

**Gap.** A project can export either size. [Refitting](layout-checks.md#adapt-a-working-copy) changes one scene in place. A vertical crop can lose the control the narrator just clicked. [Quote card](#what-was-checked) also exposed a limit with animated text.

**Test.** Start with a 30-second screen recording and two clicks near opposite edges. Keep a wide tutorial and a 15-second vertical version. Edit one shared label once. After reopening, both outputs should keep each target, cursor and caption visible without losing the reveals. Give the wide version its own thumbnail.

[Sclyp](#sclyp) is a reference for tracking, [OpenScreen](#screen-recordings) for cursor data and [Postmill](#publish-and-learn) for linked layouts. A [recording with click positions](#recording-the-same-demo-again) can test the idea before building a recorder.

### Template exchange

**Gap.** Local templates and series styles help the author. Another person still needs the right media, fonts, instructions and reuse terms.

**Test.** Share one title with a cue, preview, editable fields, version, author and asset list. In a clean library, find it by intent through both the editor and an agent. Report a missing font, edit the title and render offline. Exclude private references, chat and machine paths. Compare [MotionMaster’s search](#shared-timelines) with [Figma’s independent copies](#templates-and-authors).

### Publishing and results

**Gap.** A finished MP4 has no connection to a post inside Arclight. When two versions go live, a filename alone cannot tell the agent which version people watched.

**Test.** Begin with a [report export](#choosing-a-publishing-connection) and two known video IDs. Return the revision, variant, network and observation window for each. Distinguish zero views, missing metrics and stale reports. Then send two drafts to a mock connector. Retry without a duplicate. Real publication needs explicit approval. [OpenPost and Postiz](#publish-and-learn) are useful integration references.

### Creator catalog

**Gap.** There is no public author profile or searchable community catalog. A shared folder also cannot say whether a creator endorses a modified copy.

**Test.** Exchange two versioned packs locally. Check discovery, preview, credit, updates and withdrawal. Decide whether a public service is worth running once people reuse the packs. Compare [CapCut and Figma Community](#templates-and-authors).

### Windows

**Gap.** [Arclight Web](#what-was-checked) can save a project, but rendering its movie still needs the Mac app. A Windows creator cannot finish the job locally.

**Test.** Open one small project and render it on both platforms with the same redistributable font. Compare text bounds, key times, audio attacks, alpha and duration. Round-trip one edit to the Mac. Report unsupported properties before export. [Kinetograph](#kinetograph) ships a Windows engine. [Powermove](#shared-timelines) uses Rust and GPUI with a Mac rendering stack. Test the render before picking a UI framework.

### What could change the order

For a team already making captioned clips elsewhere, test a draft connector before building transcription. If a channel requires manual completion, surface that step before export. For a motion designer delivering overlays to another editor, test the [editable timeline handoff](#sound-for-picture) first. A Windows-only contributor can work on the portability test independently.

## What was checked

The checks used [Arclight 0.3.2](https://github.com/lexenko/arclight/releases/tag/v0.3.2) for Apple Silicon on macOS 14 or later. The public build is signed ad hoc and [isn't notarized](install.md). Manual editing and local export work offline. Agent services, media generation and transcription have [separate requirements](agents.md).

[Arclight Web](https://github.com/lexenko/arclight-web/blob/b539ca442d88ce86596b453a62e5f05c7013c412/README.md) is a separate browser editor with starter scenes, a blank canvas and editable project export. Its guide limits a project to 16 editable layers at 24 fps and directs users to the desktop app for arbitrary projects and movie rendering. This review treats Windows movie delivery as a gap.

**Before opening a project.** The MCP introduction asked for story, action and sound or silence on a shared timeline. Both `guide` with `{"topic":"story,world"}` and `arclight prompts story,world` returned the two guides. This checks what the server provides. An external workflow that connects only at export can still miss [the planning step](agents.md#start-before-the-script).

**Results from disposable project copies**

- **[Offline instruments](sound-design.md#choose-an-instrument)** · With `source` set to `local`, `sound_search` listed the nine additional voices and their pitch ranges. Searching for `acoustic guitar` returned nylon and steel strings. Searching for `guitar` also returned the electric instrument. The saved project stayed unchanged.

- **[Six-frame revision](../Examples/README.md#the-reply)** · Shifted only the Reply layer by −0.25 s with MCP. In the exported movies the three flashes moved from frames 94, 107 and 120 to 88, 101 and 114. All three linked clicks moved 12,000 samples earlier at 48 kHz. The three Call clicks stayed put. One bundled project at 24 fps. This verifies relative timing when shifting a layer. Moving a single opacity key has different semantics.

- **[Script import](../Sources/ArclightMCP/Tools+Script.swift)** · Imported a one-cue SRT, then a WebVTT file with different text and timing. In both cases `script_get` returned the [original text](../Sources/ArclightCore/Chat/ProjectScript.swift). The scene file was byte-for-byte unchanged. [Paid transcription](../Sources/ArclightMCP/Tools+AudioAnalysis.swift) can supply word times and markers. It was not invoked. There is no subtitle track for correcting or exporting those cues.

- **[Quote card](../Examples/quote-card.arclight) from 16:9 to 9:16** · `scene_refit` left the original unchanged because it could only measure the final text boxes during reveals. A separate copy with the six reveals removed exported at both sizes, 210 frames each. Simply halving the group scale reduced the smallest type from 22 to 11 px. Four labels fell below a 20 px minimum chosen for this test. Requiring that minimum correctly blocked the save.

- **[Alpes](../Examples/social-vertical.arclight) + [template tools](../Sources/ArclightMCP/Tools+Library.swift)** · Listed scene templates, instantiated `title` as a new scene, ran `layout_check` with margins and exported a 1080 × 1920 H.264 clip. The check covered all 120 frames at 30 fps. This was an already vertical project. No automatic reframing was involved.

- **[The Reply](../Examples/reply.arclight)** · The export contained 156 H.264 frames and a 6.5-second AAC track. [Three mix checks](creative-practice.md#try-the-native-tools) compared the full mix, the mix without the train and the mix without the answering clicks. The scene and source files stayed unchanged. To judge the difference, listen to the passage.

- **[Thumbnail tools](../Sources/ArclightMCP/Tools+Thumbnail.swift)** · Created two [Still Life covers](creative-practice.md#check-the-promise) using the poses at 0 and 4 seconds. Both artboards returned feed previews with a duration badge. [Variants](../Sources/ArclightMCP/Tools+Creator.swift) are separate editable artwork. This tests a layout. There was no live audience experiment.

### Repeat the portrait layout check

On a disposable copy of Quote card, send the following to [`scene_refit`](../Sources/ArclightMCP/Tools+Layout.swift). The [layout audit](../Sources/ArclightCore/Model/LayoutAudit.swift) requires measurable bounds before saving. Inspect the diagnostic and verify that the original scene file is unchanged.

```json
{"scene":"main","rev":0,"size":[1080,1920],"insets":[60,100,60,180],"layers":[{"id":"stage","x":540,"y":920,"scaleBy":0.5}]}
```

For the control, make a second copy and remove only the six `reveal` properties in the scene JSON. Export the wide scene. Repeat the request with `"minSize":20` to see the four warnings, then without it to save and export the portrait scene. The control isolates the effect of the reveals. A usable adaptation should preserve them, recompose small labels and keep both versions editable.

### Repeat the timing check

Export an untouched copy of The Reply, then send this operation to `scene_apply` on a fresh revision 0 copy. Export again to a new folder.

```json
{"scene":"main","rev":0,"ops":[{"op":"shift","id":"reply","by":-0.25}]}
```

Compare the decoded movies. The frame numbers above start at zero. They mark the first bright frame of each flash, using mean 8-bit luma above 110 in an 8 × 8 patch centered on the moving window. For sound, match the three attacks in order for each group. Cross-correlate a 120 ms excerpt of each click after a 2.1 kHz high-pass filter. Searching the entire passage for one best match can find the next occurrence of the same sample.

[Project files and CLI](projects.md) · [Scene refitting and coverage limits](layout-checks.md) · [Movie import](editing-preview.md#score-a-movie) · [Mix comparison](sound-design.md) · [Local template scopes](../Sources/ArclightCore/Library/Templates.swift)

### How to read the evidence

The [README](../README.md#how-arclight-compares) summarizes the versions reviewed. A feature can require a model, payment or account. Repository links generally point to the revision reviewed. Product guides can change. A documented feature gives no comparative measure of reliability, speed or taste.

## Three different starting points

### Kinetograph

[Beta 0.4.4](https://github.com/0xS4N4TG/kinetograph/blob/4f943f628e07177e37879cb5529332dd373daeb0/README.md) · [Studio](https://kinetograph.dev/docs/studio/find-your-way/) · [MCP tools](https://kinetograph.dev/docs/mcp/) · [Captions](https://kinetograph.dev/docs/making-videos/captions/) · [Compatibility](https://kinetograph.dev/docs/compat/)

**Start here for an existing TypeScript or HTML composition.** Kinetograph accepts Remotion-style TypeScript or HTML, including HyperFrames projects. Node runs the project and a Rust compositor draws frames. Prebuilt packages target Apple silicon, Windows x64 and Linux x64. Studio opens locally in a browser. The renderer and the editor have different browser requirements.

The editor matters as much as the engine. A creator can select a layer, mark up a frame, trim timing, edit exposed parameters and inspect the mix. A HyperFrames project can receive edits in its HTML. In a code project, a mixer fader can change monitoring while the export still takes its level from source. An agent can inspect bounds, render a strip and analyze mixed audio. SRT and VTT parsers let code display timed words.

**Arclight’s trade-off.** An Arclight project keeps native animation, instruments and Foley events editable together. It cannot run that TypeScript scene or apply a correction to the original web component. For an experimental programmable layer, try a short interface animation with two exposed controls. Change one, undo, reopen and verify that the preview and export agree. Report unsupported content before rendering. Kinetograph documents compatibility gaps and a strict mode. Its speed claims do not establish a speed difference against Arclight.

### Sclyp

[Desktop editor](https://sclyp.app/ru/) · [0.5.117 release notes](https://sclyp.app/changelog/) · [MCP repository](https://github.com/BlackOduvanchik/sclyp-mcp/blob/5f29eb2979b094e8fa8846137880e13a2a00ba7c/README.md) · [Publishing guide](https://sclyp.app/docs/publishing/)

**Start here if the source is a recording.** Sclyp records a screen, transcribes locally, finds spoken passages, styles captions and tracks a subject for a crop or graphic. The editor runs on Windows and Apple silicon Macs. The Apache-licensed repository contains the MCP adapter and plugins. The [desktop product has separate access terms](https://sclyp.app/pricing/). Its [graphics catalog](https://sclyp.app/features/motion-graphics/) and [editing recipes](https://sclyp.app/recipes/) are useful precedents for showing a technique before applying it.

| Destination in 0.5.117 | What happens after review |
| --- | --- |
| Instagram Reels | Invited beta users with eligible accounts can schedule an upload. The app must remain open and the computer awake and online. |
| TikTok | The approved movie goes to the inbox. The creator finishes posting on the phone. A calendar entry alone sends nothing. |
| YouTube Shorts | Upload the exported file manually in YouTube Studio. |

The agent can prepare a draft and request review. The creator confirms the transfer in Sclyp. The reviewed material did not establish cross-network performance reports or a public marketplace with author profiles. Both remain **unknown**. Arclight can import a recording and score the gesture. Capture, tracking and the publication calendar are gaps.

### Cinetic Studio

[Studio 3.1](https://github.com/Leonxlnx/cinetic/blob/07e41b240ad41e3831732b2257e491882b6c4ef3/README.md) · [Directing guide](https://github.com/Leonxlnx/cinetic/blob/07e41b240ad41e3831732b2257e491882b6c4ef3/skills/cinetic-studio/SKILL.md) · [Word timing editor](https://github.com/Leonxlnx/cinetic/blob/07e41b240ad41e3831732b2257e491882b6c4ef3/skills/cinetic-studio/assets/phrasing.html)

**Start here if a coding agent is already making the film.** Studio is a skill with local production and review tools. The older Remotion kit is a separate path. Studio can work with the creator’s renderer, rehearse a timed script, place words against a waveform, compare mixes at matched levels and examine pacing in the exported cut. A person can revise source code or use the focused studies. There is no requirement to adopt a new desktop editor.

Try carrying a phrase across a cut and ask a viewer when they understood the change. Then move one word against recorded speech and replay the phrase around it. Arclight already offers [playable directions](agents.md#review-and-recovery) and [mix comparisons](sound-design.md#compare-mixes). The open question is whether a short rehearsal improves an unfamiliar brief enough to justify the extra time.

## Directory

Choose the step you want to replace. Each entry links to a primary source and suggests a comparison. Specialists include agent skills and tools that handle only one step.

- **Make a scene** · [Editors](#shared-timelines) · [Code](#video-as-code) · [Directing skills](#directing-skills-and-production-kits) · [Creative exercises](creative-practice.md)
- **Work from footage** · [Speech and editing](#footage-and-speech) · [Screen recording](#screen-recordings) · [Repeatable demos](#recording-the-same-demo-again)
- **Finish the film** · [Sound](#sound-for-picture) · [Design and compositing](#design-and-finishing)
- **Reach an audience** · [Templates](#templates-and-authors) · [Publishing](#publish-and-learn) · [Connections](#choosing-a-publishing-connection)

## Shared timelines

A creator wants to point at the result, ask for a change and keep working by hand. The important question is what remains editable after the agent finishes.

<details>
<summary>Editors with shared timelines · 13</summary>

**[Jatraa](https://github.com/Phantom-Con-Artist/jatraa/blob/36e2d3a1fdc8f0aa36140e8a51567fce51e18912/README.md)**

Live web elements, per-frame constraints, motion measurements and selective undo when later edits permit it. Its authors report Linux testing and list captions as unfinished. Check that a moving label clears its target on every frame. Compare the reported failure time with [layout checks](layout-checks.md). Try undoing an earlier timing change after an unrelated color edit.

**[Genmotion](https://github.com/Afnanksalal/genmotion/blob/ccf2361604ceb3918bba7c5bcb188b9d8e80852a/README.md)**

Agents and Studio edit structured layers. Named variants, [word edits](https://github.com/Afnanksalal/genmotion/blob/ccf2361604ceb3918bba7c5bcb188b9d8e80852a/docs/CAPTION-EDITING.md) and [subtitle delivery](https://github.com/Afnanksalal/genmotion/blob/ccf2361604ceb3918bba7c5bcb188b9d8e80852a/docs/CAPTION-DELIVERY.md) cover production details. Keep a translated correction in sync across two variants. Arclight can refit one scene and reuse a style. The variant set and subtitle files still need coordination.

**[MotionMaster](https://github.com/TylabAI/motionmaster/blob/7c84b1d7f21826f539d1658e53491ae4ab123ddf/README.md)**

A Windows setup with a browser UI, local speech recognition, a rough cut and a separate motion timeline. A searchable catalog supplies editable cards for the agent. Compare time to find a suitable callout and replace it without losing timing. The catalog counts entries, several of which share renderers.

**[Powermove](https://github.com/iterative-computer/powermove/blob/27c14b564bba4c762ffb3372598c487d42bb74ce/README.md) · [MCP](https://github.com/iterative-computer/powermove/blob/27c14b564bba4c762ffb3372598c487d42bb74ce/docs/native/mcp.md)**

A native Apple silicon editor with ripple, slip and slide edits, proxies, local captions, 3D and agent-written extensions. Rust, GPUI and Metal are part of the stack. Use it for footage-heavy work or a custom effect. Compare that with moving a cue and changing notes in the same scene. The [earlier audit](audit-v1/powermove.md) predates Arclight’s movie import.

**[WeftCut](https://github.com/WeftCut/WeftCut/blob/025d1deac510259c8118381e8af8b1349229607a/README.md)**

Shows changed clips before and after agent edits. A/B roll, timed notes, code overlays and caption tracks share one timeline on Mac, Windows and Linux. Try finding the single bad change in a long agent turn. Arclight’s [Activity and restore](agents.md#review-and-recovery) have revision and scope limits.

**[Kition Motion](https://github.com/KitionAI/kition-motion/blob/de84e2fdf450ab1a80aedfa52ac78892cf99852b/README.md)**

Browser keyframes and expressions backed by a Rust/WebAssembly engine that also runs headless through MCP. A useful portability test. Open the same saved title interactively and through a headless inspector, then compare the animated values.

**[OpenMotion by Nexu](https://github.com/nexu-io/openmotion/blob/9911299e962ec668d890d52f465f31ff67fed4f4/README.md)**

Brand kits, reference-driven projects, searchable templates and cloud MCP with local and self-hosted paths documented separately. Compare the first minute of a new series. An Arclight style travels into a project copy. Finding an unfamiliar template is a different task.

**[Palmier Pro](https://github.com/palmier-io/palmier-pro/blob/eba39db77ba64a0bb4eec899c0b725681eb03155/README.md)**

Mac timeline with in-editor video and image generation and a local MCP connection. Releases after 0.7.6 use proprietary binaries. A closer alternative when the missing element is generated footage. Arclight’s [manual tools and model choices](agents.md) are useful for revising native artwork.

**[Claude Motion](https://support.claude.com/en/articles/17454997-get-started-with-claude-motion)**

On supported Claude plans, an explainer can combine code animation, recorded or imported video, captions and synthesized sound. Standalone audio file uploads are excluded in the guide. Try a chart from a brief, then ask to replace one recorded sound. Arclight imports the recording and exposes the individual events in the mix.

**[Hera](https://hera.video/changelog) · [MCP](https://hera.video/changelog/introducing-hera-mcp)**

Connected design, storyboard and motion creation, Figma input, music and narration mixed on the timeline. A strong alternative for a design team starting on the web. Animated copy alone does not confirm a general timed-subtitle track.

**[Mografy](https://github.com/mografy/mografy/blob/943e7280d2bd50988ec1db4960d38cf91281b4f0/README.md)**

A Canvas film can expose layers, controls and timed shots to a visual editor. MCP can inspect and export. Lottie and SVGA offer other delivery targets. Test a logo intended for an app as well as a movie. Arclight’s [movie and image outputs](projects.md) need a separate path to interactive formats.

**[OpenKatana](https://github.com/rk0neki/OpenKatana/blob/5fdd4f376f18ebf7a1dad1355ef337711461f8c9/README.md)**

Studio, ComfyUI Apps, CLI and MCP share project files, with code-authored WebGL shots. Compare opening the same project through different tools and exposing a custom shot’s controls.

**[BeatDesign](https://github.com/BeatAPI/BeatDesign/blob/174e652451a3533c20462acb7380008428670ff6/README.md)**

A generation canvas leads into a timeline. Take selection and produced assets are separate decisions. Check that regenerating an asset leaves the approved take on the timeline until the creator explicitly replaces it.

</details>

## Video as code

Start here for a custom effect, a programmatic series or a rendering service. A headless renderer helps with volume. A creator still needs a way to inspect one exception and correct it.

<details>
<summary>Renderers and production services · 15</summary>

**[HyperFrames](https://github.com/heygen-com/hyperframes/blob/a17498574be080ab671b40239492b74cc8ce4b28/README.md) · [hosted MCP](https://github.com/heygen-com/hyperframes/blob/afa289a529646452fb9b69e71abe132c6bcf5f24/docs/guides/mcp.mdx)**

The local framework renders HTML. Studio adds visual edits, footage, scripted cuts and animated captions. Its hosted connector can create and render in chat. A web designer can supply existing components. Keep the local CLI and the service’s account requirements distinct.

**[Remotion](https://github.com/remotion-dev/remotion/blob/6f2b63b3edd52d4e8e4a263a9315e8bb84fbfc1a/README.md) · [skills](https://www.remotion.dev/docs/agents/skills) · [captions](https://www.remotion.dev/elements/captions)**

React components, data-driven renders and Studio. Agents can edit files using skills. [WebMCP in Studio](https://www.remotion.dev/docs/agents/webmcp) lets compatible browser agents inspect geometry, duplicate sequences, seek and transcribe. The [standalone MCP server](https://www.remotion.dev/docs/license/mcp) manages licensing. Strong for a developer-owned series. Arclight’s scene JSON is directly editable in the Mac app without a React build. Check [Remotion’s own terms](https://www.remotion.dev/docs/terms) for the intended use.

**[Motion Canvas](https://motioncanvas.io/docs/) · [FFmpeg](https://motioncanvas.io/docs/rendering/video/)**

TypeScript generators let a developer express an explanation as a sequence of timed actions and inspect it in an editor. Compare cue placement on a narrated diagram. Arclight exposes the timing to a designer through native keys and sounds.

**[Revideo](https://github.com/midrender/revideo/blob/332854878639dbe5e27d5ec2e6ad862bba003437/README.md)**

A TypeScript animation engine with a headless rendering API. Useful when the product needs a rendering function. Arclight exposes a local executable and project folders.

**[MoviePy](https://github.com/Zulko/moviepy/blob/05b0babbcbe5a0d7676aa8d80d995bed689eb02b/README.md)**

Python functions cut and composite video, titles and audio. A useful control for a simple scripted edit. Track the effort of changing a timing by hand afterwards.

**[Manim](https://github.com/manimCommunity/manim/blob/498f0b9c899f492af1b56835f543c6876d8a0c6d/README.md)**

Python scenes for mathematical animation. Choose it for constructions and equations. An Arclight explainer can use a rendered sequence, at the cost of losing the mathematical objects as editable layers.

**[fframes](https://github.com/dmtrKovalenko/fframes/blob/e5e7363cfda7a15828f6cdbaa3114fac08f33a24/README.md)**

Rust scene code, GPU output and an agent skill. A reference for comparing renderer architecture. Published timings on another workload cannot predict this editor’s performance.

**[Helios](https://github.com/BintzGavin/helios/blob/52dc2c364fd985b0c44f3e328ecf9dc21a31d78d/README.md)**

A beta engine for web compositions and a CLI that renders HTML to a movie. Useful for testing whether a custom layer can seek to an arbitrary frame and return the same result.

**[DT.ly](https://github.com/dnyantra/dtly/blob/4df102c1bde5acc09956fe80af14f8ac384c2cf0/README.md)**

MCP keyframe edits, text animation by grapheme and word-highlight captions from SRT/VTT. Test a translated title with joined glyphs. Check that timing changes preserve shaping and word boundaries.

**[givemotion](https://github.com/givemotion/givemotion/blob/ca6a1fcfba6eedb277646878fb41eaa6cbe051fe/README.md)**

Publishes short briefs, outputs and agent run details, including time and token counts. Pair an Arclight example with the first attempt, extra production steps and corrections. Keep evaluation briefs separate.

**[Editly](https://github.com/mifi/editly/blob/1013ef2b296396be7ca0c89411bac4387cc8ad57/README.md)**

Declarative Node/FFmpeg assembly with transitions, custom layers and audio crossfades. A simple baseline for concatenating clips. Compare the extra work needed when a person must later revise an individual motion cue.

**[Shotstack](https://shotstack.io/solutions/agentic-video-editing/)**

One JSON edit can move through MCP, a browser editor, a template and a cloud render. Test an agent-to-human handoff with the same document and explicit editable fields.

**[Creatomate](https://creatomate.com/docs/fundamentals/getting-started/spreadsheets-and-forms)**

A spreadsheet row or form can populate and render a template. Arclight already exposes parameters. A producer still has to script or manage the list of outputs and exceptions.

**[JSON2Video](https://json2video.com/video-automation/make-com/getting-started.html)**

Make workflows connect data sources, subtitle generation and downstream publishing. A reference for unattended handoffs. State which external service owns each step.

**[Runway Workflows](https://docs.dev.runwayml.com/workflows/)**

A reusable generation graph can run behind a private API endpoint. Useful for supplying a shot. The result still needs placement, timing and review in the final sequence.

</details>

### Directing skills and production kits

These compete for the first draft even when the filmmaker already owns an editor. [Cinetic Studio](#cinetic-studio) is the clearest example.

<details>
<summary>Directing skills and production kits · 10</summary>

**[GSAP skills](https://github.com/greensock/gsap-skills/blob/aed9cfd3277740755f6bfc1155c7aa645403b760/README.md)**

Guidance on web animation, timelines, motion paths and plugins. Can an existing product interaction supply the motion for a shot?

**[Motionboard](https://github.com/krisyangdev/motionboard/blob/da75239296b8285376c481fb486e68d5a77e671c/README.md)**

A HyperFrames skill organized around shot recipes, including match cuts and type treatments. Can the agent find a transition by the job it performs, then adapt it to a new subject?

**[mimic-mcp](https://github.com/pouyashahrdami/mimic-mcp/blob/9318a84cf8cf17c5a2a4413f456e52b55803cfdf/README.md)**

Analyzes reference footage and scaffolds a Remotion edit using supplied media. Can an agent extract pacing and still produce an original treatment?

**[Kinetic studio kit](https://github.com/kineticvideo/kinetic-skill/blob/62f99a777bd21e7be6d9997a80093dc3006046ee/README.md)**

Narrated essays start from sources and a reviewed script. Word timing drives visuals and effects across sections. Can the edit survive replacing the narration with a different reading?

**[LottieFiles Motion Design Skill](https://github.com/LottieFiles/motion-design-skill/blob/4cc6b0d87afc618914317f3fcf5a0fb9f12ae039/README.md)**

Timing, easing and choreography guidance independent of one renderer. Does a focused reference improve one awkward entrance on an unseen brief?

**[LangChain Content Studio](https://github.com/langchain-ai/design-agent/blob/86d8f667796890eb6d3612dbd1b9e941782fe03f/README.md)**

Selects task-specific skills and keeps design knowledge separate from brand information. Can an Arclight agent recall the correct series constraints without making every film look alike?

**[MyLecture](https://github.com/touhid314/mylecture/blob/feb566f5639390a27d805b4e9f94518774b5f04e/README.md)**

A narration plan and a time-based HTML render function keep lesson diagrams seekable. Can the viewer jump back to the explanation of a particular term?

**[OpenMontage](https://github.com/OpenMontageInc/OpenMontage/blob/90dce92b170f808033461a063c39cb57da416998/README.md)**

Proposes concepts, costs and a sample before producing a whole film. Does previewing one risky shot first save a full regeneration?

**[Smashcut](https://github.com/legostin/smashcut/blob/7169b5a7fd921d4a0b55c30386a342c0ab36c57d/README.md)**

A storyboard tracks scene approval, review and regeneration. Optional tools cover Blender shots and voice production. Can a creator remake one scene and prove that previously accepted scenes and audio stayed untouched?

**[OrkasVideoStudio](https://github.com/Orkas-AI/Orkas-VideoStudio/blob/d0668284f11edf78341db0fff7e4957b50abb5ac/README.md)**

A shell or MCP agent assembles footage, narration, graphics and captions. Measure how much remains editable when a human takes the last cut back from the agent.

</details>

## Footage and speech

The distinction here is between scoring an existing movie and changing the edit underneath it. Arclight imports picture and first-track audio separately. After a [timing change](editing-preview.md#score-a-movie), check that the two still line up.

<details>
<summary>Footage and speech editors · 19</summary>

**[Descript](https://www.descript.com/mcp) · [Underlord](https://help.descript.com/getting-started/underlord-overview) · [web and desktop](https://help.descript.com/getting-started/install)**

Edit speech, remove filler and repeated takes, add captions and reframe through the editor or agent. Remove the first of two nearly identical sentences and listen at the join.

**[CapCut](https://www.capcut.com/tools/auto-reframe) · [captions](https://www.capcut.com/resource/video-caption-generator)**

Reframe a wide clip and add automatic captions for short-form delivery. Review the crop when the target switches sides. Template publishing has [separate requirements](https://www.capcut.com/help/how-do-i-post-a-template).

**[ChatCut](https://github.com/ChatCut-Inc/agent-plugin/blob/db8fc549b77b4fc0eb9167d5d4c0513b6ff34765/README.md)**

Local desktop or hosted agent editing with transcripts, generated media and verification on an editable timeline. Compare a desktop-only media workflow with the hosted path. Publishing a plugin does not establish an open editor.

**[invideo Editor](https://invideo.io/blog/how-to-edit-product-demo-videos-with-chatgpt/)**

An MCP agent can assemble product recordings, adjust text keyframes, sync subtitles and export. Ask for one corrected label without disturbing the timing of the demo.

**[HeyGen Video Agent](https://help.heygen.com/en/articles/12402907-how-to-get-started-with-video-agent) · [MCP](https://help.heygen.com/en/articles/18991499-what-is-heygen-computer-heygen-mcp-and-how-to-use-it)**

Build a narrated presentation with uploaded assets or an avatar from a brief. Check the cost of revising a single line. A new render can cover the whole video.

**[Kapwing](https://www.kapwing.com/video-editor/collaboration)**

A shared online edit, brand assets and comments for reviewers. Have a second person request and verify a change without exchanging full project copies.

**[OpenChatCut](https://github.com/0xsline/OpenChatCut/blob/f992924ed294a2488b8f558b9ce2fa90c7329c13/README.md)**

Word-based cuts, linked captions and placement that accounts for a speaker’s face. Test captions against a moving face and a product button at the same time.

**[MakeMyClip](https://github.com/MakeMyClip/editor/blob/83ec9626810afdf51bc1b39a946bf454aade4b16/README.md)**

Local Whisper, retake removal and transfer to Final Cut Pro, Resolve or Premiere. Inspect a cut that trims a consonant. Check the imported edit in the destination editor.

**[OpenReel Video](https://github.com/Augani/openreel-video/blob/fd72e57792795aa01afbc0968043689672e81025/README.md)**

Browser and desktop editing, styled SRT, karaoke text and compact MCP. Compare word highlighting and how much context an agent needs to edit one cue.

**[FableCut](https://github.com/ronak-create/FableCut/blob/0118cd6e1121f1cb23b9c86ea6727ac162e0ec86/README.md)**

A browser timeline backed by shared JSON and accessible over MCP or REST. Change two different tracks from a browser and an agent, then inspect undo boundaries.

**[CutVoke](https://github.com/frankShan001/CutVoke/blob/b4b8e5dfd6aa01fce90185a81326415ec081979d/README.md)**

A local timeline for agent-made edits, captions and effects with a manual finish. Change a caption by hand after a cut and confirm the agent sees the correction.

**[OpenCardboard](https://github.com/rakesh0x/OpenCardboard/blob/fbb35b3010e3413de6d3602b17a943b0d4534341/README.md)**

Local transcript editing and an operation log for recovery and undo. Interrupt an edit, reopen and verify the last accepted revision.

**[Pireel](https://github.com/pireel/pireel/blob/f5a06e00da77573c52b324864a3742f5ca706aa5/README.md)**

A video workbench that can be embedded in another app. The host supplies AI and persistence services. Evaluate the integration effort separately.

**[SynthCut](https://github.com/Relo-video/SynthCut/blob/96b1ca0e8b9935cc0d9561a3bc020f29bf9e88a0/README.md)**

MCP drives local FFmpeg timeline edits, transformations and captioning. Compare a repeatable agent-only cut with a correction made by hand.

**[Cutlass](https://github.com/1mrnewton/cutlass/blob/90a1d26239c7d09d45eaeacb2e207368d4caa607/README.md)**

Compound clips, selection or range export and an undo action for an assistant turn. Compare reverting one turn with reverting a whole scene.

**[Split](https://github.com/romeopeter/split/blob/ddca0ce84e7519876ed41041016e4a2f8936dfb4/README.md)**

Offline captions and word animation on Mac. The project describes version 1 as in development. Useful speech-to-type reference. The authors flag Windows and Linux as untested.

**[VEED](https://www.veed.io/tools/auto-video-editor/automatic-clip-maker) · [Open Edit CLI](https://github.com/veedstudio/open-edit/blob/9dc3ca0f6584121f1a089c0488d925c1358cb8a7/README.md)**

Extract captioned highlights, then transfer cuts, text and audio to a browser project. Inspect which elements remain native and which become rendered transparent clips.

**[Kdenlive](https://docs.kdenlive.org/en/effects_and_filters/subtitles.html) · [speech recognition](https://docs.kdenlive.org/en/effects_and_filters/speech_to_text.html)**

A dedicated subtitle track with Whisper or Vosk workflows. Establish a manual baseline for correction, splitting, retiming and subtitle export.

**[OpenCut](https://github.com/OpenCut-app/OpenCut/blob/179dd7dded9de6230caf25516851a016a239f191/README.md)**

The rewrite describes a plugin API, headless mode and MCP as planned. Exclude those features from the current matrix. [Classic](https://github.com/opencut-app/opencut-classic/blob/cf5e79e919144200294fb9fed22a222592a0aeea/README.md) is the earlier, archived codebase.

</details>

For [WeftCut](#shared-timelines) and [Sclyp](#sclyp), also test whether a subtitle correction survives a later transcript cut.

## Screen recordings

A product demo is often a sequence of real clicks. A separate cursor path gives the editor information that is expensive to recover from an MP4. A first Arclight experiment could import click times and positions alongside a recording and turn the accepted moves into editable camera keys.

<details>
<summary>Screen recorders · 12</summary>

**[Screen Studio](https://screen.studio/create/product-demo-videos)**

Mac capture with automatic zoom, cursor smoothing and captions. Does the shot settle before a small menu opens?

**[OpenScreen](https://github.com/getopenscreen/openscreen/blob/f8741cb18ee2f9f7d096a38f150d7b46187edc91/README.md)**

Window capture, editable cursor zooms, local captions, transcript cuts and agent tools. Try the same tutorial in landscape and portrait. Its authors warn that the project format is changing.

**[Recordly](https://recordly.dev/)**

Local analysis proposes zooms. The creator adjusts the shot and captions before sharing. Compare keeping, deleting and moving a suggested zoom.

**[Screen Beaver](https://github.com/ScreenBeaver/ScreenBeaver/blob/5a572db6740bd979520ffc908cdd87cc70053f6d/README.md)**

Windows recording, zooms, captions, local export and MCP. A practical Windows baseline for a creator who needs a demo today.

**[Cap](https://github.com/CapSoftware/Cap/blob/3e6c52cb2d115d5d771e7bbfdbfd90db7dcaec23/README.md)**

Screen recording, local editing, share links, comments, transcripts and viewer analytics. A useful review link can precede any social integration. Views on that link describe its own audience.

**[Tella](https://www.tella.com/agent)**

Edits camera and screen layouts, mistakes, zooms and captions by request. Compare how quickly an agent can fix one explanation without changing the surrounding cut.

**[openvidstudio](https://github.com/AnayDhawan/openvidstudio/blob/e6013c2faa86157b701799aec61b3aaf7776f759/README.md)**

An agent captures a running app and delivers the movie, poster and chapter descriptions. A useful model for a factual demo. Check every shown action against the product.

**[OpenPost recorder](https://github.com/getopenpost/openpost/blob/85604b6255530fb3352d5e410adf671e95ed9a12/apps/docs/content/docs/video-editor/recorder.mdx) · [agent edits](https://github.com/getopenpost/openpost/blob/85604b6255530fb3352d5e410adf671e95ed9a12/apps/docs/content/docs/mcp/mcp-guide/video-editing.mdx)**

A browser recording can move into an editable video and a social draft in one system. Compare the number of handoffs between the last corrected click and a reviewed draft.

**[Screenity](https://github.com/alyssaxuu/screenity/blob/4f9c08e4bec31bb4ccb99e167784becaa50a0c31/README.md)**

Annotate a browser capture, highlight the cursor and blur private content before sharing. Scrub a demo after a scroll or menu change. Check whether sensitive fields stay hidden throughout.

**[FocuSee](https://focusee.ai/use-cases/video-zoom-editor.htm)**

Zooms to clicks, with manual framing and per-clip overrides. Change the target from the clicked button to the panel it opened. Count the adjustments needed.

**[Clueso](https://www.clueso.io/features/screen-recorder)**

One recording supplies automatic zooms, narration, highlights and captions. Check whether the voice and framing still explain the same action after a correction.

**[Trupeer](https://www.trupeer.ai/tools/training-video-software-for-internal-documentation)**

Builds structured training material from a screen recording. Compare updating an instruction in a document and a video after a menu changes.

</details>

### Recording the same demo again

An update can make yesterday’s walkthrough wrong. Keeping the actions that produced a recording can be more useful than keeping only the pixels. These tools compete for that part of the job.

<details>
<summary>Recordings that can be repeated · 6</summary>

**[Screenplay](https://github.com/gmpetrov/agent-screenplay/blob/d3446197df115d699171ebcaf190e4884c878509/README.md)**

The agent can rehearse a scenario, record a browser or desktop app and inspect a storyboard. Rename a button. The rehearsal should expose the broken action before a full render.

**[Screenwright](https://github.com/0xjesus/screenwright/blob/4840dc272daff148cd5e226319445f4326b9bf3f/README.md)**

Scripted browser or Android steps can produce a narrated movie, burned captions and a separate SRT. Change the duration of one step. Check the following spoken line against both subtitle outputs.

**[testreel](https://github.com/greentfrapp/testreel/blob/6b685f10ec85ce5ac2fb41f84cd04d83f124f560/README.md)**

A JSON sequence or an existing Playwright test can produce a repeatable browser recording. Run the same steps at two viewport widths. Check where the interaction itself must change.

**[AIOProductOS Studio](https://github.com/AIOProductOS/studio-mcp/blob/fce9f2fe9d612f41c8a1fa30d12c6bc25c6a0eb9/README.md)**

An MCP toolset captures a web app with cursor motion, captions and directed camera moves. Compare the wait for a slow graph to load with the chosen time of the zoom.

**[VideoLane](https://github.com/talocode/videolane/blob/f1cfec720a7fc1129450a799d9052aa9d1f30fa5/README.md)**

A script becomes a plan, recording, subtitle files and a packaged YouTube upload folder. Compare the package with the final upload. A folder alone provides no publication receipt.

**[Supademo](https://supademo.com/ai) · [reporting](https://supademo.com/academy/workflows/monday-top-demo-report)**

Agents can refresh walkthroughs and use MCP to edit, translate and analyze interactive demos. Check which steps changed after a release. Keep interaction data for the hosted demo separate from video reach on social channels.

</details>

**A small test for Arclight.** Record a settings change using synthetic account data. Save the clip, a time-stamped list of clicks and the intended target rectangles. Replace one shot with a recording of the updated interface. Reuse the approved callouts, captions and sounds, then flag any target that moved out of frame. This tests the value of a reusable recording before building a recorder.

## Sound for picture

There are two distinct jobs here. One starts with finished footage and needs sound. The other changes picture and sound together until the action feels right. [Follow](editing-preview.md#tune-a-cue) and [Direct a Moment](sound-design.md#direct-a-moment) are useful for the second job. Several tools already offer editable effects for the first.

<details>
<summary>Sound tools · 8</summary>

**[Krotos Studio](https://krotos.studio/products-krotos-studio-overview) · [editor integrations](https://krotos.studio/integrations)**

Perform effects with a controller or have library sounds placed against picture in Premiere or Resolve. Compare performing a gesture to placing individual hits. Count corrections after moving the picture.

**[Effct](https://www.effct.io/about)**

Works from an uploaded cut, placing ambience and effects as separate clips in a web editor or Premiere panel. Replace one impact and keep the room tone. Then check which tracks remain editable on delivery.

**[SFX Lab Pro](https://www.sfxlab.studio/auto-sound-design)**

Suggests sounds on a multitrack timeline with manual placement, solo, meters and a sync check. Mute one family of sounds and judge whether the main action is clearer.

**[foley-forge](https://github.com/eric-rolph/foley-forge/blob/7594647ae33f8934b94febc5b6f1d6a796c44c37/README.md)**

Alpha project that detects events and exports placed sounds in editor-specific timeline formats. Optional vision models interpret physical actions. Move the cut to another editor with the cues intact. Arclight delivers a mixed movie. Individual cues stay in the source project.

**[Adobe Firefly](https://helpx.adobe.com/firefly/web/firefly-video-editor/generate-audio/generate-sound-effects.html) · [Premiere](https://helpx.adobe.com/premiere/desktop/edit-projects/edit-with-generative-ai/add-generated-sound-effects-to-your-timeline.html)**

A recorded guide can shape the timing of a generated sound effect. Compare a voiced rhythm against a written description of the same gesture.

**[ElevenCreative Studio](https://elevenlabs.io/docs/eleven-creative/products/studio) · [scoring](https://elevenlabs.io/studio-editor)**

Narration, captions, effects and automatic scoring share a production timeline. Compare a new generated take with changing one note or hit in an Arclight performance.

**[Mirelo SFX](https://mirelo.dev/sfx)**

Generates stereo Foley and ambience from video. The vendor warns that speech preservation can change the voice. Check the dialogue separately. Keep the original dialogue track when exact delivery matters.

**[Tellers](https://tellers.ai/blog/ai_sound_effects_for_video_mirelo_sfx_2_0_tellers_2026-10-14)**

Its agent can generate a continuous effects pass across an assembled sequence using Mirelo. Check that a room persists across a cut and find out how precisely a single sound can be revised.

</details>

For a listening trial, keep the picture identical, match loudness, randomize playback order and evaluate the full mix as well as individual cues. Ask whether the sound belongs to the action. A second trial can move the underlying layer to check the response to an edit. These are different tests.

## Design and finishing

For a client with an existing design system, the native deliverable can decide the tool before any generation takes place. Arclight exports a rendered overlay with alpha. That is useful for compositing, but the recipient cannot edit its underlying type or animation curves in another editor.

<details>
<summary>Design and finishing · 13</summary>

**[Jitter](https://help.jitter.video/en/articles/17600405-connect-jitter-to-your-ai-assistant-with-the-mcp-server) · [Figma replacement](https://jitter.video/changelog/2023-05-22-copy-and-paste-from-figma/)**

Agents can edit layers and motion. A designer can paste an updated Figma selection while retaining animation. Changing the original design after animation is the test. Arclight lacks that Figma round trip.

**[Figma Motion](https://www.figma.com/motion/)**

Collaborators can animate the design on the same canvas with autokey, curves and springs. Compare a group review while the source design is changing. A local project copy requires a handoff.

**[Linearity Move](https://www.linearity.io/move/)**

Animate an existing illustration or imported Figma design on Mac or iPad. Try opening the same illustration on a tablet. Arclight ships a Mac app.

**[Cavalry](https://cavalry.studio/docs/nodes/utilities/spreadsheet/)**

Spreadsheet columns drive animation data. Change the underlying table for a recurring chart and find any labels that no longer fit.

**[Lottie Creator](https://docs.lottiefiles.com/en/creator/13_ai-tools/motion-copilot)**

Motion Copilot changes keyframes, colors and interactivity in an animation editor. Choose it when the deliverable must remain an animation asset inside an app.

**[Lottielab](https://docs.lottielab.com/getting-started/faq)**

A collaborative Lottie editor with Figma import. Check imported hierarchy and file compatibility with the destination player.

**[Rive](https://rive.app/features)**

State machines and runtime data power interactive product graphics. A rendered movie can demonstrate a state change. It cannot respond to the next user interaction.

**[After Effects and Premiere](https://helpx.adobe.com/premiere/desktop/add-text-images/use-motion-graphics-templates/media-replacement-in-motion-graphics-templates.html) · [captions](https://helpx.adobe.com/premiere/desktop/add-text-images/insert-captions/auto-transcribe-video-using-speech-to-text.html)**

Motion Graphics templates allow media replacement in Premiere. Speech-to-text supports captioning. Use that pairing when another editor must swap the footage in a delivered template.

**[Apple Motion and Final Cut Pro](https://support.apple.com/guide/motion/template-workflow-motn141bc4d2/6.4/mac/26.6) · [captions](https://support.apple.com/en-vn/guide/final-cut-pro/vere399dab5e/mac)**

Publish editable titles, effects and transitions into a Final Cut workflow. Compare changing a title inside the receiving edit with returning to Arclight for another render.

**[DaVinci Resolve](https://www.blackmagicdesign.com/products/davinciresolve)**

Fusion compositing, color finishing and Fairlight audio post share an editing environment. Some advanced features require Studio. Use it for a footage conform and final mix. Compare Arclight separately on composing a cue against a moving layer.

**[Blender](https://github.com/blender/blender/blob/06e35d0b7e2d72cf81522599e3f73c895276f745/README.md)**

Model, rig, simulate, render and track a custom 3D shot. Arclight can stage and light a model. It does not replace a modeling and rigging pipeline.

**[Beutl](https://github.com/b-editor/beutl/blob/8f7aaf040c38d8c90d0138846494ccad4b55fa83/README.md) · [subtitle tools](https://github.com/b-editor/beutl/blob/8f7aaf040c38d8c90d0138846494ccad4b55fa83/src/Beutl.AgentToolkit/Tools/SubtitleTools.cs)**

Cross-platform compositing, nested scenes, shaders and audio visualizers. Agents and human editors share layers and undo history. Change the agent’s effect by hand, undo once and check what remains editable. The MIT app distributes a separate GPL FFmpeg worker.

**[Motionity](https://github.com/alyssaxuu/motionity/blob/5843fa14c2fabc72d1bcabf442acf6062ce71387/README.md)**

A browser animation editor with masks, custom easing, text animation and Lottie support. Compare making a masked title on a machine with no installed editor.

</details>

## Sharing and distribution

Three different decisions often get called “sharing”. A creator can give someone editable source, queue a video for publication or read results after it goes live. Keep those permissions and records separate.

### Templates and authors

<details>
<summary>Ways to share a template · 4</summary>

**[Arclight templates](../Sources/ArclightMCP/Tools+Library.swift) · [clean project](projects.md#sharing-a-project)**

The agent can list, save and instantiate local motion or thumbnail templates. A clean copy removes project history and chat. [Series styles](agents.md#carry-a-look-across-episodes) copy the look and selected references. A recipient still needs to review assets and rights. There is no hosted author identity, discovery across users or subscription to updates.

**[CapCut creators](https://www.capcut.com/help/how-do-i-post-a-template)**

Approved creators can post reusable templates. Platform and account eligibility matter. Author approval and a public listing are separate from a template saved locally.

**[Figma Community](https://help.figma.com/hc/en-us/articles/360038510693-Guide-to-the-Figma-Community) · [duplicate a file](https://help.figma.com/hc/en-us/articles/360040035974-Publish-files-to-the-Figma-Community)**

Search by creator or resource. A duplicate has its own history and does not follow future edits automatically. Make it clear whether the recipient gets a copy, a linked asset or an update. Preserve the original author and version.

**[Sclyp recipes](https://sclyp.app/recipes/)**

A creator can watch a reference and copy a prompt or save editing rules from a video. A recipe, an editable scene and a finished clip should appear as different search results.

</details>

### Publish and learn

**There are open-source options that combine creation, publishing and analytics.** OpenPost and Postmill both list YouTube, TikTok and Instagram. Self-hosting still takes setup. OpenPost documents direct connections and an optional provider, Zernio. Postmill lets the host or the organization supply platform app credentials for OAuth channels. Check each account separately. Permission to post does not guarantee access to every metric.

<details>
<summary>Publishing tools and channel reports · 20</summary>

**[OpenPost](https://github.com/getopenpost/openpost/blob/d47bcb414de6249e66bb34a994de49b56e08b253/README.md) · [speech](https://github.com/getopenpost/openpost/blob/85604b6255530fb3352d5e410adf671e95ed9a12/apps/docs/content/docs/video-editor/speech.mdx) · [MCP](https://github.com/getopenpost/openpost/blob/85604b6255530fb3352d5e410adf671e95ed9a12/apps/docs/content/docs/mcp/mcp-guide/tool-reference.mdx)**

Self-hostable AGPL project. Capture, local transcription, transcript cuts, captions, drafts, scheduling and metrics per destination. Setting a desired time on a draft and queuing it are distinct actions. [Analytics adapters](https://github.com/getopenpost/openpost/blob/85604b6255530fb3352d5e410adf671e95ed9a12/docs/development/analytics.md) keep missing values distinct from reported zeros. This is a useful boundary for a small integration.

**[Postmill](https://github.com/postmill-ai/postmill-app/blob/bc7aef7505ebf97cf4ee4de4e3238356f35ba61d/README.md) · [caption code](https://github.com/postmill-ai/postmill-app/blob/00652c2b38404d7bbf201c2ac85c2fb65245335f/apps/frontend/src/components/media-tools/designer/captions.ts) · [MCP](https://github.com/postmill-ai/postmill-app/blob/00652c2b38404d7bbf201c2ac85c2fb65245335f/libraries/nestjs-libraries/src/chat/start.mcp.ts) · [agent tools](https://github.com/postmill-ai/postmill-app/blob/00652c2b38404d7bbf201c2ac85c2fb65245335f/libraries/nestjs-libraries/src/chat/tools/tool.list.ts)**

Self-hostable AGPL project derived from Postiz. A multitrack design can carry separate channel layouts into scheduled posts and campaign reports. The documented video editor limits projects to three minutes at 30 fps. [Post metrics](https://github.com/postmill-ai/postmill-app/blob/00652c2b38404d7bbf201c2ac85c2fb65245335f/libraries/nestjs-libraries/src/chat/tools/analytics.post.tool.ts) and [write permissions](https://github.com/postmill-ai/postmill-app/blob/00652c2b38404d7bbf201c2ac85c2fb65245335f/libraries/nestjs-libraries/src/chat/mcp-scopes.ts) deserve separate checks.

**[Postiz](https://github.com/gitroomhq/postiz-app/blob/bf89e2ed8b8ed478e2d7d7c36bbcf6fc98ef6e2e/README.md) · [MCP](https://postiz.com/mcp) · [clip command](https://docs.postiz.com/cli/clipping)**

Scheduling, analytics and MCP. Its CLI also documents turning long recordings into captioned vertical clips and drafts. The self-hosted edition requires developer apps, approvals and scopes. Verify availability of clipping on the intended deployment before counting it.

**[Mixpost](https://github.com/inovector/mixpost/blob/70b4a3b4770c3d574787b080735a97de1666dc96/README.md)**

Self-hosted Lite covers scheduling and basic account analytics on selected networks. The cited comparison puts TikTok, Instagram, YouTube, MCP and deeper reports in Pro. Avoid planning a free three-channel workflow around Lite.

**[Flixty](https://github.com/nexusrun/flixty/blob/5a70c366cacb16552082b98377037f80487e3a39/README.md)**

Self-hosted scheduling, live broadcasts and agent access to publishing and analysis. Consider it for a channel that alternates between live streams and prepared uploads. Verify the needed provider credentials first.

**[OpusClip](https://www.opus.pro/mcp) · [calendar](https://www.opus.pro/calendar)**

Clip long material, caption, reframe and schedule through an agent. Its calendar advertises post analytics. Keep its prediction for a candidate clip separate from the audience data observed after publication.

**[Captions](https://captions.ai/help/docs/project/ai-edit) · [social posting](https://captions.ai/help/docs/project/social-posting)**

Editable AI cuts on iOS and chat-assisted drafts for TikTok, Instagram and YouTube. Review each destination. Instagram needs a Creator or Business account. External MCP posting and performance reporting remain unconfirmed.

**[Submagic](https://www.submagic.co/social-media-scheduler)**

Formats short videos, adds captions and supporting footage, previews channels and schedules posts. Test how much needs changing between the preview for a Reel and a Short.

**[Revid](https://www.revid.ai/features/social-media-publishing)**

Schedules videos to YouTube, TikTok, Instagram and X from one dashboard. Separate the publication calendar from support for editable animation layers.

**[Canva](https://www.canva.com/solutions/content-planning-scheduling/) · [automatic captions](https://www.canva.com/features/auto-caption/)**

Social templates, captioning, scheduled posting and performance reports in Content Planner. Plan and network limits matter. Check the actual format and channel before assuming one-click delivery.

**[Buffer](https://buffer.com/mcp)**

An agent can upload video, prepare and schedule posts, then request post or channel results. A candidate when the editor only needs a publishing and reporting connection.

**[Metricool](https://metricool.com/metricool-ai-mcp-guide/)**

Agent-driven reports, scheduling and publishing across connected accounts. Try a read-only performance report first. Publication is a separate decision.

**[Vizard](https://help.vizard.ai/en/articles/10848181-auto-schedule-post-ai-clips)**

Automatically places generated clips into a posting schedule with a daily limit. Check whether a creator can review a series before the first post goes out.

**[Repurpose.io](https://support.repurpose.io/en/article/quick-start-guide-1aqbuu5/)**

Distributes past and future uploads to other destinations using configured workflows. A reference for recurring cross-posts. Keep track of what already went out.

**[vidIQ](https://support.vidiq.com/en/articles/10099973-ai-thumbnail-builder) · [channel audit](https://vidiq.com/features/channel-audit/)**

Thumbnail candidates and channel diagnostics sit alongside the YouTube workflow. Ask which videos need a new cover before generating variations.

**[TubeBuddy](https://www.tubebuddy.com/tools/youtube-thumbnail-test)**

Compares thumbnails and other metadata on published YouTube videos. Inspect the audience, exposure window and success metric before interpreting a test.

**[YouTube Create](https://support.google.com/youtube/answer/13818789)**

Automatic caption generation and correction on a phone. The cited help page caps automatic captions at 60 seconds per clip. Verify the source duration.

**[Meta Edits](https://about.fb.com/news/2025/04/introducing-edits-streamlined-video-creation-app/) · [templates](https://about.fb.com/news/2026/04/one-year-of-edits-built-for-and-with-creators/)**

Opens editable template projects on a phone, shares to Instagram or Facebook and surfaces signals such as skip rate. An example of how a creator might go from a template to a measured result without a desktop handoff.

**[YouTube Studio](https://support.google.com/youtube/answer/16391400) · [content analytics](https://support.google.com/youtube/answer/12942217)**

Tests eligible titles and thumbnails against actual watch time. The cited A/B feature excludes Shorts. Arclight’s thumbnail variants and small feed previews can prepare a test, never measure it.

**[TikTok Studio](https://newsroom.tiktok.com/helping-creators-bring-creativity-to-life-with-tiktok-studio)**

Platform-native creation, account management and audience reports. Compare imported values with the platform’s own report for the same post and date range.

</details>

### Choosing a publishing connection

A file can be enough for the first experiment. A creator who already uploads manually can use [YouTube Studio’s report export](https://support.google.com/youtube/answer/9717005?hl=en). Start with two known video IDs and the two project revisions that produced them. Match each one to a report row, a date range and a metric. Leave unmatched rows visible. Ask an agent which version has more watch time for the same elapsed period, then remove one value and repeat. A missing value should change the answer to “insufficient data”.

<details>
<summary>Publishing connections · 6</summary>

**[socialdrop](https://github.com/txrbgy/socialdrop/blob/18101b256bcbf25fc34152b846f328cab2f08f2a/README.md)**

A video plus a Markdown file can carry per-channel metadata, publication links and results. The project includes a mock destination. A useful comparison for a local export folder. Keep drafts outside any watched folder that can publish automatically.

**[TryPost](https://github.com/trypostit/trypost/blob/b955e6c9be2dbde955747b81362bdf05eafb6bc8/README.md)**

An open-source calendar with MCP, API, approvals and analytics. Give the agent the role of a team member who needs review. Confirm that scheduling still respects that role.

**[TikTok Skills](https://github.com/samalyxx/tiktok-skills/blob/d81947b3a068d38311d5c5510b0b71479263e321/README.md)**

Starts with a short-form brief, shot plan, captions and review. Can analyze supplied exports before connecting an account. Separate the observed result from the agent’s theory about why the opening worked.

**[SocialBu for YouTube](https://socialbu.com/mcp-server/youtube) · [TikTok](https://socialbu.com/mcp-server/tiktok)**

Agents can prepare a YouTube upload with an SRT track. The service distinguishes an internal draft from delivery to the TikTok inbox. Verify which account holds the draft and who still has to press Publish.

**[Upload-Post](https://docs.upload-post.com/introduction/) · [MCP permissions](https://docs.upload-post.com/guides/mcp-tool-permissions)**

Per-tool permissions include access to cached post metrics. Test a read-only question with all publishing tools disabled. Show the date of the last observation.

**[Ayrshare](https://www.ayrshare.com/docs/additional/mcp-action-server) · [metrics](https://www.ayrshare.com/docs/apis/analytics/overview)**

A separate MCP server can act on accounts. Analytics expose last and next refresh times. Check the timestamps before reporting a change. Two reads of the same cached interval give one observation.

</details>

### A handoff worth prototyping

1. **Package locally.** Preserve the editable project. Export a movie, cover, subtitles and proposed copy with a revision and variant identifier. Flag missing media, fonts or credits. Offer the package even when no accounts are connected.
2. **Prepare a draft.** Start with one connector. Show the actual destination, account, format, copy, time zone and preview. An agent can prepare alternatives. Sending one requires a separate decision.
3. **Follow the result.** Distinguish a saved draft, a phone handoff, a queued upload, a live post and a failure. Retain the external ID when available. A retry should return to the same job.
4. **Read with context.** Store the network, metric definition, observation window and last refresh. Report unavailable counts separately. Compare like formats on the same network. A change in reach alone cannot identify which edit caused it.

[Back to the README](../README.md#how-arclight-compares)
