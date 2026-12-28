<p align="center"><img src="docs/assets/logo.png" width="72" alt=""></p>
<h1 align="center">Arclight</h1>
<p align="center">Motion design and sound in one native Mac editor. Work by hand or with an AI agent.</p>
<p align="center"><a href="https://github.com/lexenko/arclight/releases/tag/v0.3.2">Download 0.3.2 for Mac</a> · <a href="#try-the-edit">Try the edit</a> · <a href="docs/agents.md">Connect an agent</a> · <a href="#how-arclight-compares">Compare tools</a></p>

<p align="center"><strong>Four shorts made with Arclight</strong> · Watch with sound</p>

<table>
  <tr>
    <td width="50%" align="center">
      <a href="https://cdn.jsdelivr.net/gh/lexenko/arclight@566cff17ac7265de0ccfd2c4de1c0b8ae9163f60/docs/film/the-conductor.mp4">
        <img src="docs/film/the-conductor.jpg" width="100%" alt="A black cat in a red bow tie conducts a gramophone."><br>
        <strong>▶ The Conductor</strong>
      </a> · 0:17
    </td>
    <td width="50%" align="center">
      <a href="https://cdn.jsdelivr.net/gh/lexenko/arclight@3f78d5fc11ec289c9f7872282e59d5dc47937d03/docs/film/a-little-heavier.mp4">
        <img src="docs/film/a-little-heavier.jpg" width="100%" alt="The word LIGHT hangs from thin red wires."><br>
        <strong>▶ A Little Heavier</strong>
      </a> · 0:14
    </td>
  </tr>
  <tr>
    <td width="50%" align="center">
      <a href="https://cdn.jsdelivr.net/gh/lexenko/arclight@3f78d5fc11ec289c9f7872282e59d5dc47937d03/docs/film/two-more-seconds.mp4">
        <img src="docs/film/two-more-seconds.jpg" width="100%" alt="A pianist plays behind a lit window in the rain."><br>
        <strong>▶ Two More Seconds</strong>
      </a> · 0:23
    </td>
    <td width="50%" align="center">
      <a href="https://cdn.jsdelivr.net/gh/lexenko/arclight@3f78d5fc11ec289c9f7872282e59d5dc47937d03/docs/film/all-but-one.mp4">
        <img src="docs/film/all-but-one.jpg" width="100%" alt="An orange poppy fills the frame."><br>
        <strong>▶ All But One</strong>
      </a> · 0:19
    </td>
  </tr>
</table>

<details>
<summary>How the shorts were made</summary>

**The Conductor** started with one request in Arclight 0.3.1. The agent animated imported illustrations and scored the film in editable parts. Listen for the bassoon that annoys the cat at the start. The same instrument leads the swing band.

The other three shorts were edited, mixed and exported in Arclight. Some 3D shots and sounds were made separately, and the on-screen requests were staged for the films.

</details>

## Is Anybody There?

<a href="https://cdn.jsdelivr.net/gh/lexenko/arclight@7ab07f6d625123657daa417f8c1cf1e7bdb4afad/docs/film/is-anybody-there.mp4">
  <picture>
    <source media="(prefers-reduced-motion: reduce)" srcset="docs/film/rooftops.jpg">
    <img src="docs/film/preview.webp" width="100%" alt="Watch Is Anybody There? Birds cross the rooftops at dusk and a single window lights up.">
  </picture>
</a>

<p align="center"><strong>Is Anybody There?</strong> · <a href="https://cdn.jsdelivr.net/gh/lexenko/arclight@7ab07f6d625123657daa417f8c1cf1e7bdb4afad/docs/film/is-anybody-there.mp4">Watch with sound</a> (1:38) · <a href="https://raw.githubusercontent.com/lexenko/arclight/main/docs/film/is-anybody-there.mp4">Download MP4</a> (16 MB)</p>

> can you make a city feel lonely without showing anyone?

A window flashes three times. Across the courtyard, another window answers.
Halfway through the film, the reply moves down the timeline. How long would you wait before giving up?

<details>
<summary>How the film was made</summary>

A custom Metal renderer and generated textures created the city. Compositing, editing, mixing and export took
place in Arclight. The footage shows the real editor with a chat staged to tell the story of the edit.

</details>

## Try the edit

[Arclight 0.3.2](https://github.com/lexenko/arclight/releases/tag/v0.3.2) runs on Apple Silicon Macs with macOS 14 or later.
It is signed ad hoc and has no Apple notarization. [Verify and install it](docs/install.md)
or [build from source](docs/install.md#build-and-install-it-yourself). Back up older projects before saving.

[![The Reply in Arclight. The selected window lights up over the courtyard, with two groups of three clicks on the timeline.](docs/assets/reply-editor.jpg)](Examples/README.md#the-reply)

1. Open a copy of [The Reply](Examples/README.md#the-reply), a 6.5-second study built from the film. Press **Space** and listen.
2. Expand **Far facade** and drag the **Reply** layer about a second to the left. Its three clicks move with it.
3. Play it again. Does it still feel like someone had to think before answering?

The project works offline. You can also ask the [in-app assistant](docs/agents.md) or an [MCP agent](docs/agents.md#connect-an-ai-agent)
to make the edit. You can change every keyframe and sound cue afterwards.

## Make your first video

Open **Chat** (⌥⌘A) and describe your film. **Make it for me** lets Arclight make creative decisions through the first playable edit. To review choices along the way, open **Options** beside **Send** and choose **Step by step**. Ask for an export if you want a movie file. The agent can plan, animate, check the result and revise it while you keep the individual layers and sound cues. [See permissions and model requirements](docs/agents.md#let-the-agent-direct-a-first-cut).

Using another agent? [Connect it](docs/agents.md#connect-an-ai-agent) and ask it to make a video with Arclight. A brief is enough. For saved workflows that bring Arclight in late, see [Start before the script](docs/agents.md#start-before-the-script).

Making a series? Pause on a representative frame and choose **Chat → … → Visual style → Save as style…**.
Select it under **Series style** in the next project's creation window. Each episode gets its own copy of the look.

## Edit the sound

Open **Sound** (⌘3). Click a note or hit count in **Clips** to edit individual events. In a saved performance, [change the instrument](docs/sound-design.md#choose-an-instrument) while keeping the notes and timing. If the scene is silent, choose an effect from **Library** or import a recording.
Use **Show tracks** to see the whole arrangement or the track count to jump to **Score** or **Foley**.
To change a title and its sound together, open
**Direct a Moment → Choose layers & sounds**. [See the editing steps](docs/sound-design.md#find-and-edit-a-sound).

## Start with your own footage

Choose **File → Score a Video…** and open a local MP4, MOV or M4V. Arclight copies the picture and puts the
first audio track on a separate layer. Mute it to try a different sound design.

Drag a recording onto the timeline. Nudge it one frame with **⌥←** or **⌥→**, or use **Follow** to keep it
attached to a layer’s start. Switch to **Project** to hear how the sound carries across cuts.

[Editing and playback](docs/editing-preview.md) · [Sound design](docs/sound-design.md) · [All editable examples](Examples/README.md)

## Build a shot from scratch

Animate type, draw vector shapes, light a 3D model or move a camera through a scene. Export a movie with
mixed audio, a transparent ProRes overlay or a PNG sequence. Each project keeps its scenes in JSON, so you
can also script a batch of renders or inspect a change in Git.

[Command line and projects](docs/projects.md) · [Scene format](docs/scene-format.md) · [Architecture](docs/architecture.md)

## How Arclight compares

In [The Reply](#try-the-edit), moving the Reply layer six frames earlier moves all three flashes and their clicks together. The opening signal and the passing train keep their timing. [See the export check](docs/comparison.md#what-was-checked) or [try a different pause](docs/creative-practice.md#test-the-turn).

**Arclight 0.3.2** · Kinetograph 0.4.4 beta · Sclyp 0.5.117 · Cinetic Studio 3.1

✓ Supported · ✗ Unavailable · ◐ Limited · ? Unconfirmed · [Scope and sources](docs/comparison.md#reading-the-matrices)

| Feature | Arc<wbr>light | [Kineto<wbr>graph](docs/comparison.md#kinetograph) | [Sclyp](docs/comparison.md#sclyp) | [Cinetic](docs/comparison.md#cinetic-studio) |
| --- | :---: | :---: | :---: | :---: |
| Edit with an agent | ✓ | ✓ | ✓ | ✓ |
| Video timeline | ✓ | ✓ | ✓ | ✗ |
| [Level-matched mix A/B](docs/sound-design.md#compare-mixes) | ✓ | ? | ? | ✓ |
| [Timed captions](docs/comparison.md#editable-captions) | ✗ | ✓ | ✓ | ◐ |
| Screen recorder | ✗ | ? | ✓ | ✗ |
| [Windows export](docs/comparison.md#windows) | ✗ | ✓ | ✓ | ? |
| MCP server | ✓ | ✓ | ✓ | ✗ |
| Open source | ✓ | ✓ | ◐ | ✓ |

Kinetograph renders supplied caption files in code. Cinetic Studio is an agent skill with a word timing editor. Sclyp publishes the source for its MCP adapter and plugins.

<details>
<summary>What can an agent do through MCP?</summary>

| Task | Arc<wbr>light | [Kineto<wbr>graph](docs/comparison.md#kinetograph) | [Sclyp](docs/comparison.md#sclyp) | [Gen<wbr>motion](docs/comparison.md#shared-timelines) |
| --- | :---: | :---: | :---: | :---: |
| Render a frame | ✓ | ✓ | ✓ | ✓ |
| Write an [editable score](docs/sound-design.md#choose-an-instrument) | ✓ | ✗ | ✗ | ✗ |
| Capture the [editor timeline](docs/comparison.md#agent-tools) | ✓ | ✗ | ✗ | ✗ |
| Transcribe speech | ◐ | ✗ | ✓ | ✗ |
| Track objects in footage | ✗ | ◐ | ✓ | ✗ |
| Prepare a social post | ✗ | ✗ | ✓ | ✗ |

Arclight transcription requires a paid provider. Kinetograph tracks points through Blender. This compares [dedicated MCP tools](docs/comparison.md#agent-tools), excluding custom code and third-party plugins.

</details>

<details>
<summary>Recording, publishing and analytics</summary>

| Feature | Arc<wbr>light | [Sclyp](docs/comparison.md#sclyp) | [Open<wbr>Post](docs/comparison.md#publish-and-learn) | [Post<wbr>mill](docs/comparison.md#publish-and-learn) |
| --- | :---: | :---: | :---: | :---: |
| Record the screen | ✗ | ✓ | ✓ | ? |
| Timed captions | ✗ | ✓ | ✓ | ✓ |
| Schedule posts | ✗ | ◐ | ✓ | ✓ |
| View post metrics | ✗ | ? | ✓ | ✓ |

Sclyp scheduling is in a closed Instagram beta. TikTok needs a phone and YouTube needs a manual upload. [Publishing limits](docs/comparison.md#publishing-and-results)

</details>

**Limits in 0.3.2** · SRT and WebVTT open as script text. [Wide and vertical versions](docs/comparison.md#paired-exports) need separate edits. [Templates](docs/comparison.md#template-exchange) stay local.

[Compare more tools](docs/comparison.md#directory) · [15 creative exercises](docs/creative-practice.md) · [What to test next](docs/comparison.md#what-to-test-first)

## Project

[Roadmap](ROADMAP.md) · [Release notes](CHANGELOG.md) · [Testing a first cut](docs/0.2.0-plan.md) · [Contributing](CONTRIBUTING.md) · [Security](SECURITY.md) · [GPL v3](LICENSE) · [Support Arclight](https://ko-fi.com/ourodax)
