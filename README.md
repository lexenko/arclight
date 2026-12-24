<p align="center"><img src="docs/assets/logo.png" width="72" alt=""></p>
<h1 align="center">Arclight</h1>
<p align="center">Motion design and sound in one native Mac editor. Work by hand or with an AI agent.</p>
<p align="center"><a href="https://github.com/xndrpr/arclight/releases/tag/v0.2.0-rc.1">Download for Mac</a> · <a href="#try-the-edit">Try the edit</a> · <a href="docs/agents.md">Connect an agent</a></p>

[![A flock of birds crosses the red sky between rooftop antennas. Download Is Anybody There?](docs/film/rooftops.jpg)](https://github.com/xndrpr/arclight/raw/refs/heads/main/docs/film/is-anybody-there.mp4)

<p align="center"><strong>Is Anybody There?</strong> &nbsp;·&nbsp; <a href="https://github.com/xndrpr/arclight/raw/refs/heads/main/docs/film/is-anybody-there.mp4">Download the film with sound</a> &nbsp;·&nbsp; 1:38 &nbsp;·&nbsp; MP4, 16 MB</p>

> can you make a city feel lonely without showing anyone?

A window flashes three times. Across the courtyard, another window answers.
Halfway through the film we move the reply down the timeline. How long would you wait before giving up?

<details>
<summary>How we made the film</summary>

We built the city with a custom Metal renderer and generated textures. We composited the shots, edited the sequence,
mixed the soundtrack and exported the film in Arclight. The editor footage shows the app. We staged the chat
to tell the story of the edit.

</details>

## Try the edit

[Download Arclight 0.2.0-rc.1](https://github.com/xndrpr/arclight/releases/tag/v0.2.0-rc.1) for Apple Silicon and macOS 14 or later.
The release candidate is ad hoc signed and has no Apple notarization. [Verify and install it](docs/install.md)
or [build from source](docs/install.md#build-and-install-it-yourself). Back up older projects before saving.

[![The Reply in Arclight. The selected window lights up over the courtyard, with two groups of three clicks on the timeline.](docs/assets/reply-editor.jpg)](Examples/README.md#the-reply)

1. Open a copy of [The Reply](Examples/README.md#the-reply), a 6.5-second study built from the film. Press **Space** and listen.
2. Expand **Far facade** and drag the **Reply** layer about a second to the left. Its three clicks move with it.
3. Play it again. Does it still feel like someone had to think before answering?

The project works offline. You can also ask the [in-app assistant](docs/agents.md) or an [MCP agent](docs/agents.md#connect-an-ai-agent)
to make the edit. You can change every keyframe and sound cue afterwards.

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

## Project

[Roadmap](ROADMAP.md) · [Release notes](CHANGELOG.md) · [What remains before 0.2.0](docs/0.2.0-plan.md) · [Contributing](CONTRIBUTING.md) · [Security](SECURITY.md) · [GPL v3](LICENSE) · [Support Arclight](https://ko-fi.com/ourodax)
