<p align="center"><img src="docs/assets/logo.png" width="120" alt="Arclight logo"></p>

<h1 align="center">Arclight</h1>

<p align="center"><b>Motion design and sound in one native macOS editor.</b></p>

<p align="center"><a href="https://github.com/xndrpr/arclight/releases/tag/v0.2.0-rc.1">Download 0.2.0-rc.1</a> · <a href="#install">Install</a> · <a href="#examples">Examples</a> · <a href="#connect-an-ai-agent">Connect an AI agent</a> · <a href="ROADMAP.md">Roadmap</a></p>

<p align="center"><img src="docs/assets/hero.jpg" alt="Night Watch in Arclight with the lighthouse beam selected, its rotation in the inspector and the scene layers on the timeline"></p>

Animate an illustration, build a title sequence or design sound for a movie you already have.
Work by hand, ask the in-app assistant or connect an agent over MCP. You can move an effect by a frame,
change a keyframe or mute a layer without regenerating the rest of the shot.

> **0.2.0-rc.1 is a release candidate.** Keep a backup before saving an older project.
> Earlier builds can drop newer sound settings when they save. The optional Thumbnails workspace remains in preview.
> [Release notes](CHANGELOG.md) · [What remains before 0.2.0](docs/0.2.0-plan.md)

## Try the sound editor

1. Choose **File → Score a Video…** and open a short local MP4, MOV or M4V. Arclight copies the picture into the project and extracts the first audio track, if present. You can mute the original while you work.
2. Drag in a recording or try this in chat with a model that can use tools.

   > Keep the picture and dialogue intact. Use the bundled recordings to give the main movement a sense of weight. Leave some room before it lands. Keep each sound editable.

3. Select a cue and use **⌥← / ⌥→** to move it one frame. Right-click its waveform to leave a timed note. Use **Follow** to keep its offset from the start of a layer.
4. Click **Project** to play across cuts with the soundtrack and tails. Set **I** and **O** to rehearse a cut. Press **Return** to edit the shot under the playhead.

The picture and extracted sound are separate layers. Check sync after retiming. For a project with several
shots, use compatible aspect ratios and a joined export. [Editing guide](docs/editing-preview.md) · [Sound design guide](docs/sound-design.md)

## Who it's for

- **Illustrators and designers** can build a poster from vector shapes, type and colour palettes, then export a single frame as a PNG. A finished illustration can stay still.
- **YouTubers, filmmakers and educators** can make the pieces that go into a longer story, from an illustrated cutaway or animated diagram to a title sequence or cover.
- **Motion designers and 3D artists** can stage a model, light it, keyframe a camera move and export a clip or a transparent ProRes overlay.
- **Developers and creative coders** can edit scene JSON, drive the editor from an AI agent or render a whole series from the command line.

## Examples

Each piece below comes with an editable project. Open a copy with **File → Open**. You can explore all three offline without an AI account.

### Night Watch · 2D illustration

[![Moonlit sailboat on a blue sea beneath a lighthouse and a flock of birds](docs/assets/example-night-watch.jpg)](Examples/night-watch.arclight)

[Open Night Watch](Examples/night-watch.arclight) and scrub to **3.8 seconds**. The moonlight is a stack of short
strokes that drift across the water. Select `light-cone` and change its rotation to aim the beam from the lantern.

### Alpes · Animated travel poster

<table>
<tr>
<td width="38%"><a href="Examples/social-vertical.arclight"><img src="docs/assets/example-social-vertical.jpg" alt="Swiss rail poster with a red train crossing a viaduct below a snow-covered summit"></a></td>
<td valign="middle">

A red train crosses a stone viaduct as the sun rises behind the mountains. The peaks, fir trees and arches are custom vector symbols.

[Open Alpes](Examples/social-vertical.arclight) and select the `express` group. Move its last position keyframe earlier to speed up the whole train. Change the `alpineRed` theme colour to repaint the carriages and flag together.

For a still poster, render **3.8 seconds** at **1080 × 1920**.

</td>
</tr>
</table>

### Still Life · 3D product animation

[![A textured black rangefinder camera turns against a vermilion circle beside the words Still life](docs/assets/demo.gif)](Examples/still-life.arclight)

[Open Still Life](Examples/still-life.arclight) and change `rotationY` on the `rangefinder` layer. Watch the
lens move against the camera body while the typography stays fixed. The project includes a textured GLB adapted
from [Camera 01 by Rajil Jose Macatangay](https://polyhaven.com/a/Camera_01) under [CC0](https://polyhaven.com/license).

[Browse all 11 projects](Examples/README.md) · [Render a frame from the command line](Examples/README.md#render-from-the-command-line)

## Features

- **Editor**: Metal viewport, timeline with keyframes and markers, a layer list with thumbnails, an inspector
  generated from the engine's schema, undo, autosave, revision history with restore, a cinema viewer, and
  landscape, vertical or square canvases. Keyboard shortcuts follow DaVinci Resolve (J/K/L, I/O, and so on).
- **AI agents over MCP**: Create projects and scenes, apply small atomic edits, preview frames,
  check a project for problems, make artwork (`symbol_save` for vector shapes, `asset_write` for images from SVG or
  PNG/JPEG data), pull free assets and export. The editor’s AI panel records tool calls,
  and you can leave notes for the agent pinned to a layer and a moment in time.
- **Scene critic**: every scene write is checked for layout and spatial mistakes — text clipped off the frame or
  overlapping other text, low contrast, objects sinking through the floor or floating above it, a camera inside a
  wall, layers the camera never sees, grain that turns dark 3D rooms into noise. Problems come back to the agent with
  the exact fix (`set y=1090`), so cheaper models correct themselves. Also on the command line: `arclight critique`.
- **Asset library** includes local Foley and instrument samples. Online search covers Poly Haven models and
  textures and Openverse audio. Check the licence of each asset you use.
- **Chat in the editor** supports hosted models, local servers and CLI agents. Choose when to review a
  brief, a look, a storyboard or timing in **Settings → Chat & AI → Ask first**.
- **YouTube thumbnails (Preview)** — Enable **Thumbnails (Preview)** in Quick Start or **Settings → Appearance**,
  then press **⌘2**. Try artboards, layer effects (blend modes, clipping, masks,
  outline, shadow, glow, blur, colour adjustments), templates, A/B variants, frames pulled from your video and
  reference analysis, exported as PNG or JPG under YouTube's 2 MB limit.
- **3D spaces**: rooms and furniture from boxes, lit 3D models (`.glb`, `.obj`, `.usdz`, pulled free from Poly
  Haven or generated from a prompt with your fal.ai key), relief images with real parallax, and a camera that moves
  through it all in one shot.
- **AI pixel tools**: remove a background or select the subject on-device, plus optional generate, fill, expand and
  upscale with your own fal.ai key.
- **Layers**: text (per-character, word or line reveals, count-ups), shapes (gradients, lines that draw on),
  symbols (vector icons and logos), images, groups, repeaters (hundreds of symbols on a 3D floor: crowds, fields of
  icons) and lights.
- **Look**: perspective camera with depth of field and shake, fog, bloom, vignette, film grain, colour grading,
  motion blur and fades.
- **Animation**: keyframes with easing, JavaScript expressions (`wiggle`, `smoothstep`, live repeater statistics),
  markers, and reference audio with a waveform that is mixed into exports.
- **Audio** supports waveform editing, scrubbing, clip solo, adjustable arrangements and sound direction.
  Compare takes against the picture or audition a change with a layer temporarily muted.
  [Try a product reveal](docs/sound-design.md).
- **Design system**: theme tokens (`$fg`, `$accent`, `$display`, …), reusable Visual Style profiles, templates with
  parameters, and symbol packs made of SVG paths.
- **No third-party packages**: Swift, Metal, AVFoundation and JavaScriptCore.

## Benchmarks: with vs. without Arclight

This earlier benchmark measures successful delivery of a playable file. The [release exercise](docs/0.2.0-plan.md) evaluates creative quality separately.

The benchmark compares AI agents using Arclight with agents writing their own renderers. Across **14 runs**,
each pair used the same prompt and model, free tools and assets, and a 15-minute time limit. The task was to
deliver a playable **1920×1080 H.264 MP4 with audible sound**. The models were `qwen3.8-flash`,
`deepseek-v4.1-flash` and `qwen4-max` via Hermes Agent ACP.

<p align="center"><img src="docs/assets/bench-comparison.jpg" alt="Without Arclight versus With Arclight across 3D product spots and a kinetic explainer: failed C++ raymarchers and overlapping Python labels without Arclight versus finished MP4s with Poly Haven assets and zero critic errors in Arclight"></p>

- **With Arclight: 7 / 7 runs** finished cleanly (`end_turn`), delivered playable 1080p MP4s with verified audio
  tracks and real motion, and passed the scene critic with **0 errors**.
- **Without Arclight: 2 / 7 runs** finished (`end_turn`), **3 / 7** produced a playable MP4, and **0 / 3** completed
  the 3D product spot within 15 minutes.

| Task · model | Without Arclight | With Arclight |
| --- | --- | --- |
| Targeted edit (4 tweaks + whoosh) · `deepseek-v4.1-flash` | 437 s, 887k tokens, 33 calls — MP4 + audio | **307 s, 367k tokens (−59%), 15 calls — MP4 + audio, editable project** |
| Targeted edit (4 tweaks + whoosh) · `qwen3.8-flash` | 900 s timeout, 37 calls — MP4 + audio saved right at cutoff | **593 s, 811k tokens, 25 calls — MP4 + audio, 0 critic errors** |
| Kinetic explainer · `deepseek-v4.1-flash` | 900 s timeout, 58 calls — intermediate HTML + MP4 | **569 s, 2.04M tokens, 50 calls — MP4 + audio, 0 critic errors** |
| Kinetic explainer · `qwen3.8-flash` | 713 s, 2.51M tokens, 44 calls — **no MP4**, `72%` overlaps `MANUAL` | **588 s, 1.67M tokens (−33%), 39 calls — MP4 + audio, 0 critic errors** |
| 3D product spot (free assets) · `qwen3.8-flash` | 900 s timeout, 36 calls — **no MP4**, C++ shading bug, no audio | **620 s, 1.76M tokens, 52 calls — Poly Haven `.glb` + concrete PBR, MP4 + audio, 0 errors** |
| 3D product spot (free assets) · `deepseek-v4.1-flash` | 900 s timeout, 68 calls — **no MP4**, clipped hero, no audio | **730 s, 3.64M tokens, 71 calls — Poly Haven `.glb` + wood PBR, MP4 + audio, 0 errors** |
| 3D product spot (free assets) · `qwen4-max` | 900 s timeout, 67 calls — **no MP4**, 36/180 raw frames rendered | **638 s, 2.45M tokens, 50 calls — Poly Haven `.glb` + wood PBR, MP4 + audio, 0 errors** |

### Where Arclight helps — and where it doesn't

- **Deterministic MP4 + sound instead of brittle capture scripts.** Without Arclight, turning HTML or a 3D idea into a
  real MP4 means wiring Chrome screenshots, PIL scripts, audio synthesis and `ffmpeg` by hand — even `qwen4-max` timed
  out after 15 minutes at frame 36 of 180. Arclight exports 6 seconds of 1080p Metal graphics with mixed audio in under
  a second (`~0.8 s`), plus HEVC and ProRes 4444 with alpha.
- **Built-in 3D, free assets and automatic checks for cheaper models.** Instead of writing a C++ raymarcher from
  scratch, an agent pulls CC0 Poly Haven `.glb` models and PBR textures in one call, synthesises sound effects on
  device, and gets exact spatial/layout fixes from the scene critic (which eliminated overlaps and clipping across all
  7 Arclight runs).
- **An editable project, not throwaway scripts.** With Arclight you can adjust the counter, swap a theme token or tweak
  keyframes in the timeline and inspector, and restore saved scene revisions. On the targeted edit, DeepSeek
  used **59% fewer tokens** (`367k` vs `887k`) and **half the tool calls** (`15` vs `33`) because it edited structured
  JSON rather than rebuilding a headless Chrome render loop.
- **Where raw HTML/Canvas is better (honest caveats).** If you only want a silent animation running inside a web page
  — no MP4 file, no audio track, no GUI timeline — raw HTML5/Canvas is simpler and carries no MCP tool overhead. Also
  note the wall-clock numbers above: under Hermes ACP, every visual check goes through a separate vision model (~40–85 s
  per check), which drove most of the 5–12 minute runtime; Arclight's own frame renders take **15–45 ms**, and the
  in-app Anthropic chat passes preview images inline without that overhead.

## How the AI workflow works

<p align="center"><img src="docs/assets/ai-panel.jpg" alt="The floating AI panel showing a connected Claude Code session that is editing the project"></p>

1. You connect your agent to Arclight once (see below). Each agent session runs its own `arclight mcp` server over
   stdio.
2. You ask for a video in plain words. The agent opens or creates a project, reads the built-in guide, and builds
   a scene with all its layers in one `scene_create` call.
3. Each write comes back with the scene critic's findings (clipped or overlapping text, objects off the floor,
   layers out of shot). The agent checks its work with `render_frames` (small preview images it can look at) and
   `project_check` (missing fonts, assets, symbols or theme tokens), then fixes things with small `scene_apply`
   operations.
4. If the project is open in the editor, every change appears live. The AI panel shows which agent is connected,
   what it is doing, and its recorded changes. You can keep editing by hand, or leave a note
   ("make the counter orange") for the agent to pick up.
5. The agent, or you, exports the video.

The editor and the agent never edit the same copy: both read and write the project folder, every save is a new
revision in the project's history, and stale writes are refused.

If a scene conflicts with another edit, **Keep as Draft** saves the editor’s version under **Recovery drafts**
in the Scenes sidebar. You can reopen it later. It stays out of all-scenes exports and clean copies until
you select **Include in Scenes**. Keep the original project folder until you have resolved the conflict.

## Install

The release candidate ZIP targets Apple Silicon running macOS 14 or later. Building from source requires a Mac with Metal and Xcode.

### Download the release

1. Download the ZIP and matching SHA-256 file from [0.2.0-rc.1](https://github.com/xndrpr/arclight/releases/tag/v0.2.0-rc.1).
2. [Verify the download and open the app](docs/install.md#download-the-release). The app is ad-hoc signed and has no Apple notarization.
3. Open a copy of [Night Watch](Examples/night-watch.arclight) and play the timeline. Try changing the colour of the moon, then render a frame. No AI account is required.

### Or build and install it yourself

Apps you build yourself aren't quarantined, so macOS doesn't warn. You need Xcode (see
[Building from source](#building-from-source)):

```bash
git clone https://github.com/xndrpr/arclight.git && cd arclight
Scripts/install.sh                # builds Arclight.app and installs it to /Applications
```

More detail, including what to do if the app disappears after an update: [docs/install.md](docs/install.md). The same
steps are in the app under **Help ▸ Install & Security Guide…**.

## Chat in the editor

Enable chat in Appearance and open **AI Chat** at the bottom of the left sidebar with **⌥⌘A**.
Select a passage in a reply, type a comment and click **Add**. Select more passages or use the speech
bubble on a selected layer. Click an attachment to edit it or use × to remove it. Send once to share all
the remaining excerpts and comments as text with the selected model.

Ask the assistant to remember a project preference or enter it in **Project notes**. Notes travel with
the project and are shared with each chat provider. Keep secrets out of them. The
[beta review plan](docs/beta-review.md) covers provider switches, continuity and feedback.

Click **MCP** in the chat header to check the local project tools and see the last reply status.
A local check does not contact the model. The neighboring usage control separates context occupancy
from cumulative processing, including repeated cached input. For Codex, Arclight reads usage and tool
counts from the matching local session when available. It does not send that log to the provider.
**Ask Codex to compact at 80%** requests earlier compaction on later turns when the window size is known.
Codex decides when to summarize.

Choose a connection in **Settings ▸ Chat & AI**.

- **OpenAI API and OpenRouter** use their own keys. Save a key in Settings or use `OPENAI_API_KEY` or `OPENROUTER_API_KEY`. Environment variables take priority.
- **Ollama, LM Studio and llama.cpp** connect to a running local server. **Custom OpenAI-compatible** accepts an HTTPS base URL or loopback HTTP. The server must implement streaming Chat Completions. Select **Browse** to fetch models or enter an exact ID. Choose a model that supports tools for edits and vision for image previews. The server receives the conversation and project context when you send a message.

- **Anthropic API**: add your key (it stays in your Keychain; usage is billed to your API account) and pick the
  model and effort.
- **Vercel AI Gateway**: paste one `AI_GATEWAY_API_KEY` (stored in Keychain, or read from `AI_GATEWAY_API_KEY` /
  `~/.hermes/.env`) to route directly through `ai-gateway.vercel.sh` across Anthropic, OpenAI, Google, DeepSeek,
  Qwen and other tool-capable models with inline frame previews.
- **OpenAI Codex CLI**: the chat runs through your local `codex` CLI (`codex exec`) using your ChatGPT or OpenAI
  login and inline Arclight MCP tools, with streaming reasoning, plans, frame previews and model selection from
  `~/.codex/config.toml` / `models_cache.json`.
- **Antigravity, OpenCode and Gemini CLI** use local ACP connections. Install and sign in to your preferred CLI first. Select it from the chat model menu or Settings ▸ Chat & AI. Switching connections sends a bounded summary of earlier messages to the new provider on your next turn.
- **Hermes Agent**: the chat runs through the Hermes installed on your Mac, on the providers, models and
  credentials you set up there (OpenRouter, Alibaba Token Plan and others), so cheaper models work too. When Hermes
  wants to run one of its own tools (a shell command, a file write), the chat asks you first.

Review chat edits under **Activity**. Chat can restore existing scenes when the checkpoint, history and
ending revisions agree. It leaves project settings, media files and thumbnails alone. Changes to scene
membership or conflicting edits block restoration. If a write fails after other scenes were restored, the
editor reports the partial result and keeps the conversation.

Before building a new scene, the chat can ask you to review a short **brief**, a few **looks**, a **storyboard**
and the **motion feel**. Each look shows the same key moment at the level of finish your brief calls for.
The agent explores decisions that are still open and keeps approved elements consistent. For example, with a
palette already chosen, you might compare different compositions. Use **View large** to compare the options
and comment on individual storyboard frames. Drafts stay out of the scene list and exports and are deleted
after the build. Choose which steps you want under **Settings ▸ Chat & AI ▸
Ask first**, or say "just build it". Outside agents get the same steps from `guide("direction")`.

Experimental, off by default: the chat can run through your own installed Claude Code instead of an API key. Turn
the option on with `defaults write com.xndrpr.arclight experimental.cliChat -bool true` (or
`ARCLIGHT_EXPERIMENTAL_CLI_CHAT=1`), then choose it in **Settings ▸ Chat & AI ▸ Experimental**. It uses that install's
login, is unsupported, and is meant for your own use only.

## Connect an AI agent

The app bundle contains the `arclight` command line, which also runs the MCP server:
`/Applications/Arclight.app/Contents/MacOS/arclight mcp` (stdio). Register it once, under the name `arclight`.

**Claude Code**:

```bash
claude mcp add -s user arclight -- /Applications/Arclight.app/Contents/MacOS/arclight mcp
```

**Hermes Agent**:

```bash
hermes mcp add arclight -- /Applications/Arclight.app/Contents/MacOS/arclight mcp
```

**Cursor, Codex, VS Code and other MCP clients**: add a stdio server with this command. Most clients take an
`mcpServers` entry like this one (for Cursor, in `~/.cursor/mcp.json`, or `.cursor/mcp.json` in a project; VS Code uses
`"servers"` with `"type": "stdio"` in `.vscode/mcp.json`):

```json
{
  "mcpServers": {
    "arclight": {
      "command": "/Applications/Arclight.app/Contents/MacOS/arclight",
      "args": ["mcp"]
    }
  }
}
```

Codex reads TOML from `~/.codex/config.toml`, or writes it for you with
`codex mcp add arclight -- /Applications/Arclight.app/Contents/MacOS/arclight mcp`:

```toml
[mcp_servers.arclight]
command = "/Applications/Arclight.app/Contents/MacOS/arclight"
args = ["mcp"]
```

You don't need to type these: pick your agent/harness in the AI panel, Settings ▸ External agents, or Help ▸ Install & Security
Guide to copy the exact command or config with the right path for your copy of the app.

Then start a new agent session and ask, for example: *"Create an Arclight project at ~/Movies/Arclight/Launch.arclight
with a title card that says 'Launch day', then a 72% statistic with a crowd."* Open the project in Arclight to watch
it being built. To start the server on a particular project, pass `--project <path>` after `mcp`.

## A quick tour

<p align="center"><img src="docs/assets/editor-light.jpg" alt="Still Life in the light theme with the 3D camera model selected and its material settings visible"></p>

- **Welcome window**: create a project, open one, or pick a recent one. New projects go to `~/Movies/Arclight` by
  default.
- **Left sidebar**: *Scenes* (a video can have several), *History* (every saved revision of the current scene, yours
  and the agent's; compare or restore any of them) and *Assets* (images, video, audio and fonts in the project).
- **Viewport**: the Metal preview, with move/scale/rotate handles, alignment tools and guides. Press **P** for the
  cinema viewer.
- **Timeline**: layers with their keyframes, markers, the work area and the audio waveform. Space plays,
  J/K/L shuttle, I/O set the in and out points.
- **Inspector**: every property of the selected layer, generated from the schema, with keyframe and expression
  buttons on each row. With nothing selected it shows the scene: camera, look (post effects) and theme tokens.
- **AI panel** (**⌥⌘A**): a floating panel with a chat, connected agents, notes for the agent, and the activity
  feed with scene history.
- **Export** (**⌘E**): Export video with mixed audio as H.264, HEVC or ProRes 4444 with alpha. Choose a PNG sequence for silent frames.

**Help ▸ Keyboard Shortcuts** (**?**) lists the rest. The editor comes in nine app themes (Dark, Light, Gruvbox,
Nord, Tokyo Night and others), separate from the theme of your video.

## Command line

The same binary is the app, the MCP server and a command-line renderer. From a source checkout, use
`swift run arclight …`; with the app installed, `/Applications/Arclight.app/Contents/MacOS/arclight …`.

```
arclight [open <project.arclight>]       open the editor
arclight render <project> [--scene ID] [--time S]... [--scale F] [--transparent] [--out FILE.png]
arclight export <project> [--scene ID]... [--format mp4|hevc|prores|png] [--scale F] [--fps N] [--out DIR] [--join]
arclight validate <project>              check every scene against the schema and expressions
arclight check <project>                 every problem project_check finds (fonts, assets, symbols, tokens)
arclight critique <project> [--scene ID] [--strict]
                                         layout, spatial, contrast and motion checks; --strict exits 1 on errors
arclight info <project>                  project and scene summary
arclight new <path.arclight> [--name N]  create an empty project
arclight docs [--out FILE.md]            print the scene format reference
arclight mcp [--project <project>] [--chat]
                                         run the MCP server on stdio
arclight --version
```

The editor keeps existing exports and numbers new copies. CLI and MCP exports and saved renders stop if
the destination exists. Choose a fresh path for each run. Movies include unmuted scene audio, and
`--join` also includes the project soundtrack and audio tails, even for a single scene. Missing or unreadable
required audio stops movie export. PNG sequences are silent and use a separate `<name>_png` folder.

`arclight snapshot` (renders the editor UI off-screen to a PNG) and `arclight clickprobe` (replays clicks into
off-screen views) are development tools; see [CONTRIBUTING.md](CONTRIBUTING.md).

## Project format

A project is a folder with the `.arclight` extension:

```
Launch.arclight/
  project.json          name, canvas size, fps, theme tokens, scene order
  scenes/<id>.json      one scene per file: layers, keyframes, expressions, camera, look, audio
  assets/               images and audio
  fonts/                project fonts, registered automatically when the project opens
  symbols/*.json        project symbol packs
  templates/*.json      project templates
  exports/              rendered videos (default output folder)
  .history/             every saved revision of every scene
  .arclight/            the activity log (activity.jsonl) and notes for the agent (notes.json)
  .state.json           what the editor last showed (scene, selection, playhead), for the agent
```

The full property reference is generated from the engine's schema: [docs/scene-format.md](docs/scene-format.md).

### Sharing a project

Use **File → Export Clean Project** to make a copy without local chats, history, notes or drafts. Review media, metadata and licences before posting it. See [sharing and agent permissions](SECURITY.md#sharing-and-agent-permissions).

## Building from source

You need macOS 14 or later and Xcode with the Swift 6 toolchain: the editor uses SwiftUI macros, which the
standalone Command Line Tools don't ship. If `xcode-select` points at the Command Line Tools, prefix the commands
with `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer`.

```bash
swift build                       # debug build
swift run arclight                # run the editor from the build folder
swift test                        # unit, render and editor-model tests
Scripts/bundle.sh                 # release build of dist/Arclight.app (ad-hoc signed)
Scripts/install.sh                # bundle.sh, then install to /Applications
```

Shaders are compiled at runtime, so no Metal toolchain is needed. [docs/architecture.md](docs/architecture.md) explains
how the code is organised.

## Contributing

Pull requests are welcome. [CONTRIBUTING.md](CONTRIBUTING.md) covers setup, the checks CI runs, the code
conventions, and how to add a layer type, an MCP tool, a panel or an example. Please follow the
[code of conduct](CODE_OF_CONDUCT.md), and report security problems privately as described in
[SECURITY.md](SECURITY.md).

[Support Arclight on Ko-fi](https://ko-fi.com/ourodax)

## License

Arclight is free software under the [GNU General Public License v3.0](LICENSE). By opening a pull request, you agree
that your contribution is licensed under the same license.
