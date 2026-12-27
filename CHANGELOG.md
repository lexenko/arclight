# Changelog

All notable changes to Arclight are documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and this project adheres to
[Semantic Versioning](https://semver.org/spec/v2.0.0.html). While the version is 0.x, minor releases may change the
project format; older projects keep loading.

## [Unreleased]

## [0.3.2] - 2026-12-28

### Added

- Nine offline instruments in Sound and `sound_phrase`. Choose nylon-string, steel-string or electric guitar, tenor sax, harmonica, vibraphone, kalimba, synth bass or pulse lead.
- Optional **Copy film prompt** in **Connect an agent**. The `story,world` guide works before a project exists, through MCP or `arclight prompts story,world`.
- **The Conductor** joins the README gallery with its original stereo mix.

### Changed

- Connected agents receive story, picture and sound guidance from the first brief. A new scene prompts a joint review whether picture or sound comes first. Approved scripts and edit-only requests keep their scope.
- `sound_search` lists the playable instruments and pitch ranges. A named instrument can be found locally before searching online for a recording.
- Score feedback checks timing and accents across instruments. Reviews no longer prescribe a sustained score or a specific replacement instrument. **Pulse** can use the action alone.

### Fixed

- Long Chat messages no longer show a large blank space after the last line when you jump to the bottom or resize the panel.
- ⌘C copies the selected text in Chat with a Russian keyboard layout. ⌘A selects the message.
- The external MCP introduction no longer points agents to tools available only in Chat.

## [0.3.1] - 2026-12-28

### Added

- Three recorded instruments for editable scores. Short strings alternate bow strokes on repeated notes. Sustained violins and French horn have soft and firm takes.
- Compare the full mix with the score alone at matched loudness in an audio-capable chat. Both versions use the same passage and can include picture.
- **Animate → Change text** keeps shared words or letters visible as a title changes. **Word lift**, **Letter ripple** and **Color sweep** add emphasis without rewriting the line. Try the new **Type in motion** example.
- Agents can create spheres, cylinders and rounded boxes as reusable 3D models in the project.

### Changed

- The directing guide pairs the hardest musical passage with motion early. Mix and cut reviews point to doubled parts, short string notes and effects that may mask the score.
- Cut review flags abrupt camera speed changes and checks 3D visibility against the rendered frames. It reports scene findings once across all preview strips.

### Fixed

- Hover over a completed Chat reply to copy it from the bottom right. One button copies the full reply, even when tool activity separates the paragraphs.
- Opening the step list in Chat keeps the conversation and draft in place.
- Chat shows readable review captions when a tool returns an encoded image or audio clip.
- A single score edit can save up to 12 parts of up to 60 seconds each without hitting a combined three-minute limit.
- Layout checks skip unrelated artwork on dense timelines and can detect gaps between two image layers.
- Editor captures fit the timeline to the scene even when a keyframe falls beyond the end.
- Asset searches accept file extensions such as `.glb`.

## [0.3.0] - 2026-12-27

### Added

- Direct a Moment. Select picture layers, music and Foley together. Compare the proposed edit with the original at the same playhead, then apply or discard it.
- Edit individual notes and hits from the Clips list. Change timing, duration, pitch, level or instrument. Split recordings at silent gaps or a point you choose.
- Save a mix for A/B playback, loop a passage, match loudness and restore sound while keeping the picture intact.
- Use recorded piano and cello performances, alternate Foley takes, tempo changes, shared room acoustics and source distance controls.
- Preview creative directions with picture and sound. Optional Director’s Eye reviews in Codex can flag changes against the original brief.
- Choose whether Codex can review audio for one reply or a whole chat. Each excerpt is limited to 15 seconds. Revoke access at any time.
- Add point lights, spotlights, projected light, soft shadows, haze and emissive surfaces. Set editable text along a curve.
- Refit editable scenes for another aspect ratio and check text placement, chart proportions and brand colours across export frames.

### Changed

- Motion and Sound share the canvas and playhead. Each workspace keeps its own scroll position.
- Large mixes open with grouped waveforms. The Clips list shows every part by name. Show tracks expands the full arrangement.
- Browse sounds by family and preview them from their waveforms. Silent scenes open directly in the Sound Library.
- Chat shows creative progress above collapsed tool details. Scroll up to pause automatic scrolling. First-cut and audio review options sit beside Send.
- The director now gets guidance to test picture and sound together early, compare performances at matched loudness and keep drafts for review.

### Fixed

- Faded and nested masks could reveal hidden artwork or affect unrelated layers.
- A/B playback and loudness measurements could use different ranges. Cut reviews could include muted tracks or show frames out of sync with audio.
- Replacing an audio file could leave stale waveforms and timing data. Failed imports could leave recordings and credits out of sync.
- Switching providers could show model names and prices from the previous provider.
- A failed movie export could overwrite an existing file before both audio and video finished.
- Invalid note characters, short chord extensions and extreme numeric inputs could crash the editor or agent tools.

## [0.3.0-rc.1] - 2026-12-27

### Added

- Open the note and hit editor from the count beside a part in Clips. Move, trim, add, duplicate or delete events and adjust pitch or level.
- Split Foley recordings at silent gaps or at a point you choose. Each clip keeps a reference to the original recording.
- Select picture layers, Foley and Score together in Direct a Moment. Preview the combined change and undo it in one step.
- Extend Codex audio review from one reply to an entire chat. Access is optional and revocable. Each excerpt is limited to 15 seconds.
- With audio permission, the agent can audition a different instrument or mute a part, then compare both mixes at matched loudness against the same frames.

### Changed

- Large mixes open with grouped waveforms. The Clips list shows every part by name. Choose Show tracks to expand the full arrangement without paging.
- The Sound Library groups recordings by family and shows waveform previews. Silent scenes open directly in the Library.
- Selecting a clip keeps the playhead in place. Use Go to first cue to skip leading silence.
- Chat shows creative progress above collapsed tool details. Scroll up to pause automatic scrolling and return to the bottom to resume.
- First-cut preferences and audio review permissions now live in the Options menu beside Send.
- First-cut guidance asks the agent to test picture and sound together early, explain revisions and keep drafts for comparison.

### Fixed

- Returning to History could briefly hide saved previews. Workspace tabs now switch without a crossfade.
- Changing providers could leave model names and prices from the previous provider in Chat.
- Replacing an audio file could leave stale waveforms, loudness readings and speech timing.
- Trimming a scene could leave part of a selected sound range outside the scene.
- Clipping masks in nested groups could affect unrelated layers.
- Failed sound imports could leave audio files and credits out of sync.
- A failed movie export could overwrite a previous export before both audio and video finished.
- Short chord extensions, invalid note characters and extreme numeric inputs could crash the editor or agent tools.

## [0.3.0-beta.1] - 2026-12-26

- **Motion and Sound** share the canvas and timeline. Switch tabs without losing your place. Transitions respect Reduce Motion.
- **Direct a Moment.** Select a passage or layer, compare the proposed change with the original at the same playhead, then apply or discard it. Undo an applied revision in one step.
- **Commercial layouts.** Check brand colours, chart proportions and text placement across export frames. Refit editable scenes for another aspect ratio.
- **Recorded performances.** Shape notes with touch-sensitive instruments, vary Foley takes at their original speed and move a sound closer or farther away.
- **Light and type.** Project light through haze, soften shadows, adjust surface finishes and flow editable text along a curve.
- **Product direction.** The agent is prompted to demonstrate benefits and check specifications against the brief before including them in an ad.
- **Mask fades.** Fading a 2D mask to zero keeps the image hidden. Fading out the last masked layer no longer reveals the mask itself.
- **Direct a first cut.** Give the agent a feeling and let it choose a direction, or compare short World previews with sound. Optional Director’s Eye in Codex checks the cut against your brief and can request repairs. Additional reviews use quota.
- **Sound mixing.** Compare a saved mix with the current edit, loop a selected range, shape fades and balance Score, Ambience, Foley and Voice. Ask for a change from the timeline with the selected passage and comparison context.
- **Music and sound design.** Turn recorded gestures into harmony, compose editable parts over tempo changes, carry sound across a cut and place clips in a shared stereo room. Audition several bundled Foley takes together on supported clients.
- **Check sound against motion.** Inspect movement between accents, compare measured attacks with contact times and check how the mix changes through the ending. These checks can flag passages for listening.
- **Lighting.** Shape depth with point and spot lights, emissive materials, fog and filmic tone mapping.
- **Generation controls.** Preview external audio requests locally, check previous attempts and catch silent or unusable results before importing them.

## [0.2.1] - 2026-12-24

- **Scene playback.** Short scenes prepare one mix off the main thread using the export mixer. Seeking and looping reuse it. Scenes over three minutes stream only nearby clips.
- **Make it for me** starts a playable edit without routine creative approvals. Choose **Step by step** for checkpoints. Existing conversations, explicit preferences and media permissions are preserved.
- **Source material.** Approve reading a public HTTPS landing page in chat. The model receives bounded static text, inline colour, font and graphic hints. No scripts or automatic redirects.
- **Sound.** Four included instrumental recordings with timing notes and five effects for graphic motion. The agent can fit recorded keystrokes to text reveals or stepped cursors and continuous textures to strokes. Effects can follow quieter music when there is no reference track. With `review_cut`, the agent can spot isolated words on short last lines, recurring effects and transitions where only music plays.
- **Export.** A clock warns when a recognised movie predates project changes. Fixed literal hex opacity such as `#142033@0` in gradients.

## [0.2.0] - 2026-12-24

Start with a blank canvas or [bring in a movie](docs/editing-preview.md). Watch the whole project across cuts, edit sound on the timeline and export the joined film. [Sound design](docs/sound-design.md) includes local recordings, spotting, editable effects, mix comparisons and optional listening for supported models.

### Since the release candidate

- **Direct a first cut** in a new chat. Skip routine creative checkpoints for that conversation. Optional first-reply Codex permissions cover importing images generated in this chat and reviewing up to ten audio excerpts from one scene.
- **Series styles.** Save a frame with its typography, project theme and optional direction. Pick it when starting a new episode. Each project keeps its own copy. Existing assets with matching names are preserved.
- **Editor captures.** Agents can render a scene's viewer and timeline into a still or short silent clip, including reverse scrubs. The capture excludes the desktop and chat.
- **Fixes.** A trimmed parent's children stay hidden. Revised movie exports from chat keep the earlier file. The saved-style picker distinguishes missing references from unrelated project images.

The Mac download targets Apple Silicon and macOS 14 or later. It is ad hoc signed and has no Apple notarization. [Verify the ZIP and install](docs/install.md). Back up existing projects before saving them with the new version.

## [0.2.0-rc.1] - 2026-12-24

The first release candidate brings the picture and sound workflow together. Open an existing movie, build an editable sound pass, then watch the cut across scenes. See [Editing a film with sound](docs/editing-preview.md) and the [sound design guide](docs/sound-design.md).

### New since beta.3

- **Score a Video** copies a local movie into the project and extracts its first audio track as an editable WAV. A populated scene stays intact.
- **Project playback** follows the joined cut with the project soundtrack and audio tails. Rehearse a range, jump between cuts and open a shot for editing.
- **Sound editing** adds frame nudges, trimming, solo, looping, optional audio scrubbing and effects that follow a layer’s start.
- **Sound direction** guides the next creative pass. Set the role of music, the character of the sounds and their perceived distance. Visual style remains available under Direction.
- The editor bounds the picture cache, improves timeline menus and empty states, and can ask Codex for earlier context compaction.

### Before you update

Back up projects before editing. Older builds may drop arrangement settings on save. Start with short SDR movies supported by macOS. Picture and extracted audio remain separate. Joined export requires compatible aspect ratios and re-encodes the picture.

This is a candidate for testing. The [final release exercise](docs/0.2.0-plan.md) is still open. Please report the model, project settings and exact time of any playback or export mismatch.

## [0.2.0-beta.3] - 2026-12-24

Try asking Arclight to add sound design to a silent scene. It can explore two musical ideas, play them against the same movement and develop the chosen one into editable tracks. See the [sound design guide](docs/sound-design.md).

### Sound design

- Compare two short arrangements against the same frames before writing any tracks. Review a busy passage with and without selected layers at matched loudness.
- Optionally approve up to ten scene audio excerpts for one chat reply. Single-use permission remains available.
- Read selected sound clips by id and accept empty optional gate and pan fields in note lists.
- Add a chat note to a sound clip or the scene audio from the timeline, inspector or chat selection. Notes keep the clip and scene time.
- Adjust sound intensity locally by switching between sparse, balanced and full arrangements. Mark optional clips in the inspector. Existing scenes play as before.
- Shape recorded textures with pressure, pitch and pan curves. Four additional sounds cover fine grains, brittle scatter, viscous flow and foam.
- Review up to four moments in one permission request with matching picture frames. Listening tools flag excluded parts and report which revision was returned.
- Keep short, scheduled sounds audible at their onset during editor playback.

## [0.2.0-beta.2] - 2026-12-24

### Sound design

- Ask the agent to score motion with the built-in recordings. It can play musical lines, turn a recorded gesture into percussion and place accents at visible contacts. Try the [sound design guide](docs/sound-design.md).
- The local library includes 50 Foley recordings and 131 instrument samples across 23 voices. Playing them requires no audio generation service. Your chat model may still require a network connection and use account quota.
- Each part becomes an editable audio clip. Change the instrument while keeping the notes, revise one part, or undo a batch together. The new `sound_phrase` tool can also play a slice of an audio asset in the project.
- Check the mix against frames and waveforms. Temporarily omit layers for comparisons and check levels across the joined edit before export.
- Audio-capable chats can audition a sketch or a mono scene excerpt of up to 15 seconds. Sending project audio to the model requires approval. Other models can inspect timing and levels. Use the exported movie to check the full project soundtrack and tails across cuts.
- Checking provider availability no longer requests the stored Keychain password data.

### Art direction

- Added on-demand guides for colour, light, material, drawing, timing, cuts and reading conditions.
- Frame sheets now include both ends of the shot by default. Use `around` to inspect adjacent poses and
  `values` to compare grayscale thumbnails with the originals.
- Reduced false motion warnings on layered backgrounds, timed entrances and intentional cuts.
- Fixed guidance for keyframing nested effects such as a moving shadow.

- Chat now shows the assistant a close-up of newly generated artwork on generation or native import. It can
  check the source before placing it, including proportions and details that suggest the wrong subject.
- Independent review checks local shapes before reading the scene as a whole. It compares the first
  impression with the brief and checks the construction of factual illustrations.
- Open looks draw from different families of techniques. Typography, data and product films get specific
  checks for legibility, quantities and the action that demonstrates the product.
- Fixed single-scene `render_frames` requests with `time` returning a default sequence instead of the requested frame.
- Fixed some indexed PNGs appearing in the asset browser but disappearing on the canvas and in exports.

## [0.2.0-beta.1] - 2026-12-22

This first 0.2 beta focuses on the picture. The new sound design workflow is planned for a later beta.

### Art direction

- Chat compares draft stills together before asking you to choose a look. A small grayscale view helps the agent judge whether the compositions read differently. Edits invalidate earlier previews.
- Storyboard review checks the proposed frames in order. The agent can inspect details at a larger scale and check for missing artwork before presenting a sequence.
- Codex CLI users can enable **Independent art review** in **Settings → Chat & AI**. A fresh viewer reads the images without the brief. The reviewer checks that reading and the artwork together before asking for any edits. After a rejection, Arclight automatically corrects and reviews drafts up to three times. Repeated rejected frames pause the loop. You can inspect the saved draft and continue from chat. This option is off by default and uses extra time and account quota.

### Reviewing the work

- Open chat images in a separate window, zoom in and pan across details.
- Leave notes on individual storyboard frames in the chat or large viewer. Send them together so the artist can see which scene and time each note refers to.

### Authoring

- Inline SVG artwork supports repeated marks with variations in spacing, size and angle. See the Arclight `marks` guide for examples.

## [0.1.11-beta] - 2026-12-21

This maintenance update makes briefs easier to read and protects work when you restore a scene, share a project or export a new version.

**For scripts and MCP clients** choose a fresh output path for every export. A file that already exists is now preserved.

### Chat

- Briefs use larger, higher-contrast text and spaced paragraphs. The choice banner keeps Reply in chat and Show visible in narrow panels.
- Live speed is marked as an estimate and appears only while enough text is streaming. The counter clears during tool calls, pauses and pending choices. Finished turns use output tokens and model time when available.
- Local preview builds show a Preview label. The app and command line report the packaged version.

### Project and export safety

- The editor keeps existing exports and numbers new copies. CLI and MCP exports and saved renders now refuse to overwrite an existing destination. A failed or cancelled export leaves earlier files intact.
- Movie exports stop on missing narration or sound effects. Use a joined master for the project soundtrack and tails. PNG sequences preserve dots in scene names.
- Clean copies include project music and check referenced files before sharing. Dropping several sounds adds clips without replacing narration.
- Opening an empty or draft-only project no longer creates a starter record. A missing indexed scene or thumbnail blocks loading until repaired. Indexes with an unsupported format version are left untouched.
- Keep a conflicting scene as a recovery draft, then add it to the scene order when ready. The editor asks before deleting a scene, thumbnail page or artboard.
- Undo respects detached thumbnail themes. External edits invalidate stale Redo. Delayed image jobs leave results in Assets if the original edit is no longer current.
- Chat checks saved scene revisions before restoring and reports partial writes. Conflicts keep the conversation intact.
- Panel shortcuts no longer trim a layer. Unsupported Cut commands leave sounds and keyframes in place. Agents see the selected artboard layer when editing thumbnails.

## [0.1.10-beta] - 2026-12-17

### Highlights

- Explore three editable examples. Night Watch is a moonlit coastal illustration, Alpes replaces the vertical call to action with a rail poster, and Still Life includes a textured 3D rangefinder.

- Preview sounds in Assets with Play and Stop. Assigning a track to the scene is a separate action.
- Connect OpenAI, OpenRouter, Ollama, LM Studio, llama.cpp or a custom OpenAI-compatible server. Browse available models or enter a model ID. Model support for tools and images varies.
- Chat uses the theme accent, shows statistics once per turn and offers quote notes on assistant replies only. Asking a separate question keeps a pending choice open.
- Inspect artwork at native resolution, compare shots across scenes and check contrast, scale and motion hierarchy.
- Animate with group compositing, camera parallax, 2D motion blur, held poses, curved strokes, textured effects and wrapped styled text.
- Check sound against narration and across cuts. Joined exports support project audio tracks, adjustable tails, EQ, width and gain automation.
- Batch scene operations, shorter project updates and smaller saved transcripts reduce repeated work.

See the [beta testing notes](docs/next-release.md) for examples and limitations.

### Also in this beta

**Thumbnails (Preview)** is an optional workspace at an earlier stage than the rest of the beta. Enable it in Quick Start or Settings → Appearance. Its tools and layout may change.

- Review files with File → Export Clean Project before sharing. The copy leaves out chats, private notes, history and editor state.
- Approve paid fal.ai jobs in a native prompt. External imports, asset replacement, scene and thumbnail deletion and exports outside the project also ask for approval through Arclight’s agent tools.
- Retry failed chat saves. Pending changes stay in memory while the project is open.
- Conflicting saves keep your draft open. Save a copy to preserve both versions. Failed reloads keep the last working project visible.
- Importing another file with the same name keeps both files by default. Agents can request replacement explicitly.
- Docked chat floats when space is tight and returns to the dock when the window grows.
- Switch editor colors without losing the current settings page. Panels, dialogs and buttons follow the active palette.
- Describe a look in your own words or use Ask AI to draft a style request. Detailed controls remain available.
- Resize docked and floating chat live. Long conversations lay out visible messages on demand.
- Choose built-in chat, external agent activity, scripts and thumbnails independently in Quick Start or Appearance.
- Select text in chat to add a comment. Edit or remove individual attachments and send several alongside layer notes.
- Ask the assistant to remember a project rule. Review and edit saved decisions in Project notes.
- Agents receive cut timings and hints about differences between adjacent scenes. The patterns guide includes eight approaches to motion and composition.
- Search assets across media, fonts, symbols and templates. The library loads in the background.
- Copy app details in Settings → About when reporting a problem. Arclight tools and skills have distinct icons.
- Filter images and audio by use. History stays available from the clock next to Assets.
- Switch text and illustration variants under Project → Languages without duplicating scenes.

### Added

- Check local project tools with the MCP button in chat. Usage distinguishes context occupancy from cumulative processed tokens.
- Switch connections in chat, including experimental Antigravity, OpenCode and Gemini CLI support.
- Set Visual Style, save references and import a script for all chats in the project.
- Pin selected layers to a message and open project asset previews in tool details.
- Find the tutorial, release notes and GitHub or email feedback in Help.

### Changed

- New connections receive a compact summary of the conversation. Agents receive scene order, script excerpts and guidance on matching cuts.
- The inspector starts with Essentials. All properties and the timeline menu reveal more controls.

### Fixed

- Give ACP agents time to acknowledge Stop. Recover failed choice answers and show usage limits in chat.
- Separate context occupancy from token usage and show speed on hover. Approximate rates use ≈.
- Keep toolbar borders and rename fields stable and follow the editor appearance in Settings.

## [0.1.9] - 2026-12-15

### Added

- Persistent visual style memory (`StyleProfile`, `StyleLibrary`) stored per project in `.arclight/style.json` and globally across projects in `library/styles/<id>/` (including reference assets and theme tokens), managed via `style_get`, `style_set`, `style_presets`, `style_apply`, `style_save`, and `style_delete` MCP tools, `<visual_style>` / `<project_scenes>` chat context injection, and a Visual Style popover editor in the AI panel.
- Codex built-in `image_gen` preference (`--native-image-gen`, `"Codex built-in"` catalog option, and `CodexStreamParser` support for native Codex image generation events).
- Dedicated `guide("motion")` craft guide and `SceneCritic` non-blocking motion diagnostics flagging mostly-static visual plates and abrupt unbridged slideshow cuts.

### Changed

- Strengthened prompt instructions and `scene_get` responses (asset visual inspection reminders) so assistants inspect existing scenes/assets before matching styles, follow all explicit user constraints, and build layered motion choreography instead of static infographic slides.

## [0.1.8] - 2026-12-15

### Added

- Codex CLI chat backend (`codex exec`) with catalog loading from `~/.codex/config.toml` and `models_cache.json`, MCP server auto-configuration, turn timing, usage reporting, and session resume.
- Vercel AI Gateway chat backend (`VercelGatewayCatalog`) with model selector support and Keychain / `.env` credential resolution.
- Multi-harness MCP connect selector (`MCPHarnessPicker`) in the AI panel's Activity guide, Settings ▸ AI ▸ MCP, and **Help ▸ Install & Security Guide…**, generating copy-ready commands or configs for Claude Code, Codex CLI, Hermes Agent, Cursor, VS Code, Claude Desktop, Codex `config.toml`, and generic stdio MCP clients.
- `SceneCritic` scene layout/overlap/motion checks integrated into MCP scene operations, compact MCP tool annotations/harness descriptions, and the `studio-room` example project.

### Changed

- Motion feel (`ask_choice` stage `motion`) previews now default to looping playback when explicit timestamps aren't supplied, render smoother warmup frames at 15 fps with a subtle progress bar during frame generation, and support hover-to-play inline after a choice is answered.
- `PillButtonStyle` now reflects disabled state cleanly (dimmed opacity and arrow cursor) and choice card confirmations work immediately even while a CLI/Codex turn is still finishing teardown in the background.

### Fixed

- Fixed Codex turn-local item and choice ID collisions (`item_1`, `item_2`, …) across resumed turns by scoping parser IDs per turn and deduplicating legacy transcripts on load.
- Fixed Codex `ask_choice` and `update_plan` drops when `item.started` emitted empty `{}` arguments before `item.completed`.
- Fixed Codex cumulative session token reporting (`turn.completed` totals are diffed into per-turn deltas across live turns and app restarts), resolved context windows from `models_cache.json` (e.g. `gpt-6.*` models), and suppressed benign `clamping ... hook timeout` notice spam.
- Replaced synchronous `Process.waitUntilExit()` calls in `CodexChatBackend` and `CLIChatBackend` with an async `ProcessExitWaiter` + full stderr draining to eliminate cooperative thread-pool stalls on process exit.
- Restored prior chat backend kind when reloading transcripts so switching backends reliably clears foreign `cliSession` IDs and injects `<arclight_instructions>`.

## [0.1.7] - 2026-12-13

### Fixed

- Hardened project sandbox containment (`PathGuard`) against symlink parent escapes, extended Hermes raw-input path checks, enforced explicit approval cards for Hermes web fetches and outside-project file searches/reads, added percent-decoding and integer overflow/bounds guards in glTF/GLB asset loading, required HTTPS (with a 50 MB download cap) across image providers and endpoints, hardened Keychain storage accessibility (`AfterFirstUnlockThisDeviceOnly`), and protected Keychain and `.env` caches with thread-safe locking.
- Fixed chat Markdown prose caching across light/dark theme switches, fixed multi-PDF attachment ordering, separated fal-only AI tool gates (Inpaint/Outpaint/Upscale/Depth/3D) from general image-generation credentials so Alibaba Token Plan keys only unlock supported generation, fixed the docked AI status pill unread badge check, restored `--setup ai:` floating panel state, eliminated chat thread row hover layout shifts, and replaced legacy tap gestures with standard accessible controls.

### Changed

- Simplified popover management (`FastPopover`, `PopoverMenu`, `ThemedControls`) by removing `PopoverToggle` state wrappers and window-move observer rebuilds, replaced `TimelineView` animation overhead in the effort slider with a static theme-aware control, unified duplicate JSON-RPC transports, model pickers, thread rows, and floating drag regions across Core and Editor, and decomposed long functions and oversized chat/AI/MCP/audio/3D modules (`functions_80_lines` reduced from 34 to 8, zero non-shader Swift comments).

## [0.1.6] - 2026-12-13

### Added

- Hermes Agent as a chat connection (Settings ▸ AI ▸ Chat): the chat runs through the Hermes installed on your Mac,
  on the providers, models and credentials you configured there. The model list is read from Hermes itself, the
  composer's model menu picks any of them, and turns report their tokens and context like the API chat does.
- Alibaba Token Plan as an image provider (Settings ▸ AI ▸ Images): qwen-image and wan models generate images on
  your Token Plan key, read from Hermes's `~/.hermes/.env`. fal.ai stays available.
- Permission cards in the chat: when Hermes wants to run one of its own tools (a shell command, a file write), the
  chat shows what it is about to do and waits for your Allow or Deny. Arclight's own tools — confined to the open
  project, every change revertible — run without asking.

### Changed

- Settings ▸ AI is one compact pane: connection, model, effort, the direction stages the AI asks about, and web
  search; image and 3D providers each get their own key and model pickers.
- Menus and popovers across the editor (Add Layer, symbols, templates, inspector fields, the chat's model pickers)
  open as themed in-app panels instead of system menus.
- The chat's tool server keeps the project fixed: the AI can't open or create another project, and the files it
  saves or exports stay inside the project folder. A write aimed outside the project by Hermes's own tools is
  refused outright and said so in the chat.

## [0.1.5] - 2026-11-21

### Added

- The chat shows what each turn cost. Every message has its time; under each reply a line gives how long the turn
  took, its tokens and its cost (hover for the model, input, output and cache tokens, model requests, tool calls and
  context size). A ring in the chat header shows the limit that matters now and opens into all of them: the plan's
  5-hour and weekly limits with when they reset (command-line agent) or the API's rate limits, how full the context
  is, and what this chat has used. Limits appear after the first reply, when the provider reports them.
- A sound clip or the scene audio picked in the timeline opens in the inspector, with all its fields.

### Changed

- A new look for the chat: each turn's tool calls and thinking fold into one line ("Worked for 4s · 3 steps: read
  the scene, edited the scene…") that opens into the steps, replies carry an author line, days are divided, your
  messages sit in tinted bubbles, and the composer is a card. A new chat starts with suggestions.
- The editor answers faster (measured on a 78-scene project, main-thread time until the app is responsive again):
  selecting a layer about 170 → 110 ms, moving the playhead 100 → 55 ms, opening another scene 360 → 270 ms, opening
  another chat 260 → 110 ms, typing in the chat 200 → 15 ms a key, a streamed reply 215 → 30 ms a frame.
- Scrubbing the timeline keeps up at 60 fps on big scenes (a step went from 25–50 ms to 12 ms).
- Switching between Motion and Thumbnails takes less than half as long (430 → about 180 ms, 660 → about 250 ms) and
  happens behind a short fade, so panels and the viewer are never seen half-resized. Coming back to Motion returns to
  the scene that was open.
- Long lists in the inspector (more than 8 sound clips) start folded, and each row says what it is ("3  whoosh-1  at
  2.4 s").
- Changing a setting redraws only what shows it, not the whole window.
- The app is less than half the size (22.0 → 9.3 MB): debug symbols are no longer shipped inside it.
- Every clickable in the chat and every sound clip shows the pointer.
- Each thumbnail export option says the size it writes.
- `Scripts/install.sh` quits a running editor (it saves first) instead of stopping.

### Removed

- Performance mode and its toggle: it lowered the preview resolution, which made no difference you could feel;
  scrubbing is fast without it.
- One-time migrations of settings from older versions (AI panel width, canvas snapping).

### Fixed

- Taps on the trackpad (tap to click) were often lost, mostly in the top bar, unless the pointer stopped first: a
  finger resting on the trackpad sends an empty scroll that cancelled the click. Every tap now clicks.
- A vertical thumbnail exported for YouTube came out landscape. It is now 720×1280 (a Shorts cover); other shapes fit
  inside 1280×720 with their own aspect.

## [0.1.4] - 2026-11-19

### Added

- Several chats per project: each is kept in its own file, listed newest first with its status (working, waiting
  for an answer, failed), and can be renamed or deleted. A chat keeps working while another is in front. The single
  chat of an older project becomes one of its chats.
- A Chats window (⇧⌘A, or the window button in the AI panel): the chat list on the left, the chat on the right, ⌘1…9
  to switch, so the chat can sit on another screen while the editor plays.
- Messages written while the AI is working go into a queue and are sent when it finishes; "Send now" stops the
  current turn and sends them at once.
- Going back: under a message, "Edit from here" puts the scenes back to how they were when it was sent, removes the
  messages after it and puts its text back in the field; "Revert this turn" puts the scenes back and keeps the
  conversation. Both work for messages sent from this version on.
- Project notes (the note button in the chat header): the script, the rules of the piece, which models to use — sent
  to the AI with every message, in every chat of the project.
- The composer picks the chat model and how hard it thinks, and attaches the frame the viewer shows.
- The thumbnail Generate bar picks the image model, with prices.
- Export can be cancelled, and Hide keeps it running: "Exporting…" in the top bar brings the export back.
- `arclight bench <project> --scene ID` (frame times of a scene played as the editor plays it) and `arclight uibench
  <project>` (how long the editor takes to answer common actions).

- The AI measures sound instead of guessing. `mix_check` renders the scene's whole mix and reports overall loudness
  (LUFS) and true peak, every clip against what plays with it and against the voice, and the problems: distortion, a
  clip louder than the voice, clips that are buried or silent, cuts that click. It returns a picture too (spectrogram,
  loudness curve with speech shaded, clips as lanes, markers).
- `audio_analyze` reports loudness in LUFS and true peak, the character of a sound (brightness, energy per band,
  attack, tail, strongest tone) and its faults, and with `image:true` a spectrogram. Every tool that makes or imports
  a sound reports the same measurements, and `sound_search {measure:true}` measures the first results.
- Sound clip effects: `lowpass` and `highpass` filters, `reverb` in a `space` (room, hall, plate, cathedral) with its
  tail, `rate` (stretch without changing pitch), `reverse` and `pan`. `duck` lowers a clip by so many dB while the
  scene audio is speaking. All of it is heard in the editor and in exports.
- A master limiter on playback and export keeps overlapping clips from distorting; a scene's `loudness` (LUFS) brings
  the exported mix to a target such as −14.
- Synthesised sounds: `bloop`, `sub`, `pad` and `bell`, a `soft` amount that rounds any preset off, and pitch ±24.
- The scene inspector edits the audio track and every sound clip (all fields), and `scene_get` lists them in full.
- `audio_transcribe`: the words of a voiceover with the time each is spoken (ElevenLabs Scribe on fal.ai, saved per
  file in the project), with `find` for one phrase and `mark` to write markers on words.
- The chat asks about sound by ear: `ask_choice` has a `sound` stage whose options play on the card, on their own and
  in the scene's mix, so a matter of taste is picked by listening instead of guessed.
- Sound notes per project (`sound_notes`, `.arclight/sound.md`): what the user liked and rejected is kept across
  chats and shown to the AI with every message.
- The AI's instructions for sound were rewritten: it is told it cannot hear and must measure, to run `mix_check` after
  every sound edit, to ask when a word can be read two ways, and `guide("sound")` now covers levels against the
  voice, what words like "velvety" or "bloop" mean in parameters, restraint and timing. The first sound tool of a
  session carries the short version.
- Sounds can be placed by `level` (dB against the scene audio) instead of a bare gain.
- Sound clips and the scene audio take `pitch`: a shift in semitones (−24…24, −12 = an octave lower) that keeps the
  length, so trims, fades and timing stay put. It is heard in editor playback, drawn in the waveform and mixed into
  exports; processed copies are rendered once into `~/Library/Caches/Arclight/fx`. In the inspector, `scene_apply`
  (`{"op":"sound","id":"x","pitch":-3}`) and the place options of the sound tools.

### Changed

- Playback is much smoother: animated models are posed on the GPU (a scene with 17 animated models went from about
  57 ms to 12 ms a frame), the playhead moves without redrawing the rest of the editor, and the viewer draws at the
  scene's frame rate and size while playing.
- Video export is about twice as fast: the next frames are prepared while the GPU draws the previous ones.
- The chat stays responsive on long conversations and while the AI edits: an AI edit re-reads only the scene it
  changed and only the new lines of the activity log; a streaming reply re-parses only its last paragraph.
- Scrolling up while the AI writes stays where you scrolled; a button jumps back to the latest.
- Stop also ends a tool call that is running, and the button says "Stopping…" until it has.
- A click on a sound clip or the scene audio selects it (Delete removes it) instead of moving the playhead.
- The export sheet remembers its choices while the project is open. Exporting every scene to separate files numbers
  them in the order of the Scenes list ("03 scene-2b"), so editors list them in that order.
- The AI pill counts an agent as connected only once it has used this project in the last 30 minutes (every agent app
  starts an Arclight server, used or not).
- Toggling Performance no longer redraws the whole editor; the chat stays built while Activity is shown; the chat's
  tabs slide like the other tab strips; the chat's model picker opens with an animation.

### Removed

- Support for projects, folders and settings from before the app had its current name.

### Fixed

- The thumbnail Generate button no longer overflows its bar.
- The release build with warnings as errors failed on a deprecated FFT call in the audio analysis.

## [0.1.3] - 2026-11-16

Sound and moving models: the AI scores a scene with effects, music and voiceover, and 3D models play their own
animation.

### Added

- 3D models play their own animation: a .glb/.gltf with bones, shape keys or moving parts plays its first clip on loop
  on a model layer. New model fields `clip` (name or number, or "none"), `clipSpeed`, `clipOffset` (put copies out of
  step), `clipLoop` and `clipTime` (keyframe to scrub), in the inspector's Animation section. `asset_import` lists a
  model's clips and exports a .blend to .glb through Blender when it is installed.
- Sound for the AI: scenes take any number of sound clips (`sounds`) over the reference audio, each at its own time,
  played in the editor (a new Sounds lane on the timeline) and mixed into exports. `scene_apply {"op":"sound",…}`
  adds, moves and removes them.
- `sound_search` / `sound_import`: free Creative Commons sound effects and music from the web (Openverse: Freesound,
  Jamendo, Wikimedia), commercial-use licences by default; credits are written to `assets/CREDITS.md`.
- `sound_synth`: 20 motion-graphics effects made on the device for free (whoosh, swipe, riser, reverse, impact, boom,
  hit, pop, click, tick, blip, beep, ding, chime, success, error, glitch, typing, sparkle, drop).
- `voice_generate`: voiceover with the Mac's system voices (free, offline) or ElevenLabs on fal.ai.
- `sound_generate`: AI sound effects and music on fal.ai (ElevenLabs Sound Effects and Music, Stable Audio).
- `audio_analyze`: tempo, beats, onsets, phrases between pauses and the loudest moment; can write them as scene
  markers (`beat-1`, `bar-1`, `hit-1`, `line-1`…) to animate to. New guide topic `sound`.
- Audio clips take `length` (seconds played); a clip's fade-out now ends where it stops being heard.
- Assets ▸ Audio: add a file as a sound clip at the playhead; + Layer ▸ Sound Effect….

- Free asset library: `library_search` and `library_import` find and import ready-made CC0 3D models (~500) and
  tiling textures (~900) from Poly Haven at no cost. A model's glTF is packed into one .glb. The AI looks there
  before paying to generate a model or texture.
- Web search in the in-app chat (Anthropic's web search and fetch, about 1 cent per search, up to 5 per reply),
  shown as steps in the chat; turn it off in Settings ▸ AI ▸ Chat. If the organization has web search disabled, the
  chat carries on without it.

- AI model picker in the chat header and Settings ▸ AI: image and 3D models with their fal.ai prices, or Auto, which
  picks by purpose (Seedream 5.5 for photos and cut-outs, GPT Image 2.6 for graphics, Z-Image Turbo for drafts;
  Trellis 2 for 3D, Trellis for drafts).
- `image_generate` takes `purpose`, `transparent`, `quality` and raw `options`; `model_generate` takes `model` and
  `quality`. Results say which model made them and its price.
- Chat progress bar: the AI posts its plan (`update_plan`), shown as goal, step n of m and what it is doing now.
- Chat history: New chat keeps the old one; reopen or delete past chats from the history menu.
- Full-size AI panel (button in the panel bar, or double-click it).
- Chat replies show lists, headings and code, with a copy button; runs of tool calls fold into one line.

### Fixed

- GPT Image on fal.ai failed with HTTP 422 (the size was sent as "1536x1024"); each model now gets its size in the
  shape it takes, within its pixel limits, and a rejected request falls back to another model.
- ⌘C and ⌘A copied or selected layers instead of the selected chat text.
- The chat's message box sometimes jumped to full height until you clicked elsewhere.
- The chat is saved when you send and during long turns, not only when a turn ends.

## [0.1.2] - 2026-11-16

3D spaces: the AI can build a whole place and move the camera through it.

### Added

- **Depth-correct 3D**: a solid 3D layer now hides what is behind it whatever the list order, so walls, floors,
  furniture and figures stay right as the camera moves. Layers on one plane (a label on a panel) still draw in list
  order.
- **Box layer** (`box`): blocks and furniture, or a whole room with `"inside": true`. Each face takes a colour or a
  tiled image and is shaded from one light direction; seen from outside, a room's near walls drop away like a
  dollhouse.
- **Model layer** (`model`): 3D models from `.glb`/`.gltf` (built-in reader), `.obj`, `.usdz`, `.ply` and `.stl`,
  lit (matte, glossy or clay), solid, with fog and depth of field. Add one with **Model (3D)…** or drop the file on
  the canvas.
- **Relief images**: an image with a depth map (`depth`, `depthAmount`) becomes a 3D surface with real parallax.
- **AI**: `model_generate` makes a 3D model of one object from a prompt or a picture (fal.ai image-to-3D) and can
  place it in a scene; `image_depth` makes the depth map for a relief. Both need your fal.ai key. The guide has a
  `space` topic (rooms, things in them, light, camera moves including the dolly zoom) and the chat builds a place
  as one space when the story happens in one.

## [0.1.1] - 2026-11-16

Thumbnails, AI pixel tools and a chat with the AI inside the editor.

### Added

- **Thumbnails workspace** (**⌘1** Motion, **⌘2** Thumbnails): YouTube thumbnails live in the same project as your
  scenes, as pages of artboards that share the project's theme (or detach from it). A board canvas shows all
  artboards, with a tool bar (move, text, rectangle, ellipse, line, place image, hand, zoom) and Figma/Photoshop-style
  keys. A feed preview shows the thumbnail at YouTube's sizes with the timestamp badge. Export is PNG or JPG, with a
  YouTube preset that stays under 2 MB.
- **Layer effects** for text, shape, symbol and image layers, in thumbnails and motion scenes: blend modes, clip to
  the layer below, masks (alpha or luma), outline, drop shadow, glow, blur and colour adjustments. Images take `fit`
  (cover or contain) and `crop`.
- **Thumbnail helpers**: six built-in thumbnail templates, A/B variants that change one thing at a time, the best
  frames from your video (by face and sharpness), and references (a YouTube thumbnail by URL, analysed on-device for
  palette, text, faces and layout).
- **AI pixel tools**: remove a background and select the subject on-device with Apple Vision, no key needed. With
  your own fal.ai key (**Settings ▸ AI ▸ Image generation**, stored in the Keychain): generate, generative fill,
  expand and upscale. Each result is a new asset and one undoable edit. Agents can choose the generation model per
  call.
- **Chat in the editor**: a Chat tab in the AI panel (**⌥⌘A**) with your Anthropic API key (**Settings ▸ AI ▸ Chat**).
  It streams replies and thinking, shows each tool call with its pictures, and takes pasted or dropped images and
  files. Before building a new scene it settles the direction with you on cards: a brief, a few looks, a storyboard
  and the motion feel, each a cheap draft scene you pick with a click (**View large** to compare full size).
- **MCP**: `thumbnail_*` tools, `image_*` tools, `frame_extract`, `reference_add`, `reference_analyze` and
  `thumbnail_variants`; `guide("thumbnails")` and `guide("direction")`; draft scenes (`draft: true`, hidden from the
  scene list and exports, cleared with `scene_delete {drafts: true}`) with their own theme tokens.

### Changed

- The AI panel's notes, agents and activity feed moved to an **Activity** tab next to Chat.
- Switching between Motion and Thumbnails, and between scenes, is much faster on large scenes.

### Fixed

- A text layer's font `size` was refused in thumbnail edits, and variant names with non-Latin letters made invalid
  artboard ids.
- Importing a symlinked file copied a dangling link into `assets/`.

## [0.1.0] - 2026-11-11

The first public release, **Arclight 0.1.0 (alpha)**: a native macOS editor and renderer for motion graphics,
made to be driven by AI agents over MCP. It's early software. Expect rough edges, and please
[report what you find](https://github.com/xndrpr/arclight/issues).

### Added

- **Live editor**: Metal viewport, timeline with keyframes, layer list with thumbnails, a schema-driven inspector,
  DaVinci Resolve-style shortcuts, undo, autosave, a cinema viewer and vertical or square canvases.
- **AI agents over MCP** (`arclight mcp`): agents build a scene in one call, edit it with small atomic operations,
  check their work with preview images, create their own artwork (`symbol_save` for vector shapes, `asset_write`
  for images from SVG or PNG/JPEG data) and export. Every call appears in the editor's floating AI panel, with
  one-click revert. Works with any MCP client that runs a server over stdio.
- **Layers**: text (per-character, word or line reveals, count-ups), shapes (gradients, lines that draw on),
  symbols (vector icons and logos), images, groups, repeaters (hundreds of symbols on a 3D floor: crowds, fields of
  icons) and lights.
- **Look**: perspective camera with depth of field and shake, fog, bloom, vignette, film grain, colour grade, motion
  blur and fades.
- **Animation**: keyframes with easing, JavaScript expressions (`wiggle`, `smoothstep`, live repeater stats),
  markers, and reference audio with a waveform. Number settings inside a layer's object settings take their own
  keyframes, such as a light's `"pool": {"intensity": {"k": [[0, 0], [1, 1.2]]}}`; the inspector shows their value at
  the playhead and edits them through the object's *Edit as JSON…*.
- **Design system**: theme tokens (`$fg`, `$display`), theme presets, templates with parameters and symbol packs
  (SVG paths). A colour can be a token at a given opacity, `"$accent@25"` (0–100 %), anywhere a colour is accepted,
  gradient stops included.
- **Export**: H.264, HEVC, ProRes 4444 with alpha, or PNG sequences, with your voiceover mixed in.
- **Project format**: a `.arclight` folder of small JSON files (one per scene) plus assets, fonts, symbols,
  templates and a full revision history. The reference is generated from the engine's schema:
  [docs/scene-format.md](docs/scene-format.md).
- **Command line** (`arclight`): `render`, `export`, `validate`, `info`, `new`, `docs` and `mcp`, plus `check`, which
  reports every problem the MCP `project_check` tool finds (schema, expressions, missing fonts, assets and symbols,
  unknown theme tokens) and exits non-zero if there are any. The off-screen `snapshot` and `clickprobe` tools are
  for development and CI.
- **Notes for the agent**: leave a request pinned to a layer and a moment in time while you watch; the agent sees it
  through `editor_state` and answers with `note_resolve`.
- **Eight example projects** in `Examples/`, each in a different style: `kinetic-type`, `data-bars`,
  `spotlight-crowd`, `quote-card`, `lower-third`, `social-vertical` (9:16), `logo-sting` (a custom symbol) and
  `three-steps-light`. All of them pass `arclight validate` and `arclight check`, and use only fonts that ship with
  macOS. Each one is described in `Examples/README.md`.
- No third-party dependencies: Swift, Metal, AVFoundation and JavaScriptCore. Builds with the Command Line Tools;
  Xcode isn't needed.

### Fixed

Found while preparing the release and fixed before it:

- **Security:** ids and names that an MCP agent passes (`template_instantiate` scene ids, `asset_import` names,
  `template_save` ids) could contain `../` and write files outside the project or library. Ids and file names must
  now be plain names (letters, digits, `-` and `_`, plus the extension for assets); anything else is rejected with
  an error, never rewritten. The editor goes through the same check.
- **Data loss:** importing a file that was already in the project's `assets/` folder deleted it. Deleting the open
  scene kept its undo history, so ⌘Z wrote the deleted scene back to disk.
- The MCP server and the CLI no longer crash on huge, negative or non-finite numbers; they answer with an error.
  Limits: canvas sides up to 16384 px, frame rate up to 1000 fps, scene duration up to 86400 s. A hand-edited
  project with numbers beyond them fails to export with a clear error. `project_create` checks size and fps like
  `project_update`, and `template_instantiate` changes nothing when it fails.
- CLI: a bad number (`--time abc`, `--scale 0`) is an error with a non-zero exit instead of a silent default;
  `render` with several times suffixes only the file name; `export` lists `png` in its usage and errors.
- Bloom includes 2D layers when `post.bloom` is set (it used to light only 3D layers). Scenes that set bloom and
  have 2D layers now glow.
- Centred and right-aligned text with tracking no longer counts the trailing tracking, so it sits where its `x`
  says. No hairline shows where glyphs touch (negative tracking).
- Rendering: glyph and symbol caches are keyed by size; symbol sprites and atlases update when their art changes,
  and aren't shared between projects; export always draws at full quality, whatever the viewer was set to.
- Expressions containing the word `return` inside a string are evaluated as expressions. `arclight check` and
  `project_check` classify problems by where they come from.
- Editor: canvas snapping follows the one *Snapping* setting (an old canvas-only switch is read once); hover never
  shifts layer or template rows; clicking a keyframe stops playback; zoom limits include the Fit scale; numbers
  that round to a whole value print without a trailing dot; a renamed project retitles its own window.

### Known limitations

- **The app is ad-hoc signed and not notarized.** macOS warns the first time you open a downloaded copy. To open
  it:
  1. Unzip `Arclight-0.1.0.zip` and move `Arclight.app` to `/Applications`.
  2. Open it once and dismiss the warning. Then open **System Settings ▸ Privacy & Security**, scroll to
     *Security* and click **Open Anyway** next to "Arclight was blocked". Confirm with your password or Touch ID.
     (On macOS 15 and later, right-click ▸ Open no longer skips this step.)
  3. If macOS reports damage, stop and follow the [installation guide](docs/install.md).

  Building from source with `Scripts/install.sh` avoids the warning entirely. See
  [docs/install.md](docs/install.md). A Developer ID signed and notarized release is planned.
- Requires macOS 14 or later on a Mac with Metal.
- The project format may still change before 1.0. Old projects will keep loading.

[Unreleased]: https://github.com/lexenko/arclight/compare/v0.3.2...HEAD
[0.3.2]: https://github.com/lexenko/arclight/compare/v0.3.1...v0.3.2
[0.3.1]: https://github.com/lexenko/arclight/compare/v0.3.0...v0.3.1
[0.3.0]: https://github.com/lexenko/arclight/compare/v0.2.1...v0.3.0
[0.3.0-rc.1]: https://github.com/lexenko/arclight/compare/v0.3.0-beta.1...v0.3.0-rc.1
[0.3.0-beta.1]: https://github.com/lexenko/arclight/compare/v0.2.1...v0.3.0-beta.1
[0.2.1]: https://github.com/xndrpr/arclight/compare/v0.2.0...v0.2.1
[0.2.0]: https://github.com/xndrpr/arclight/compare/v0.2.0-rc.1...v0.2.0
[0.2.0-rc.1]: https://github.com/xndrpr/arclight/compare/v0.2.0-beta.3...v0.2.0-rc.1
[0.2.0-beta.3]: https://github.com/xndrpr/arclight/compare/v0.2.0-beta.2...v0.2.0-beta.3
[0.2.0-beta.2]: https://github.com/xndrpr/arclight/compare/v0.2.0-beta.1...v0.2.0-beta.2
[0.2.0-beta.1]: https://github.com/xndrpr/arclight/compare/v0.1.11-beta...v0.2.0-beta.1
[0.1.11-beta]: https://github.com/xndrpr/arclight/compare/v0.1.10-beta...v0.1.11-beta
[0.1.10-beta]: https://github.com/xndrpr/arclight/compare/v0.1.9...v0.1.10-beta
[0.1.9]: https://github.com/xndrpr/arclight/compare/v0.1.8...v0.1.9
[0.1.8]: https://github.com/xndrpr/arclight/compare/v0.1.7...v0.1.8
[0.1.7]: https://github.com/xndrpr/arclight/compare/v0.1.6...v0.1.7
[0.1.6]: https://github.com/xndrpr/arclight/compare/v0.1.5...v0.1.6
[0.1.5]: https://github.com/xndrpr/arclight/compare/v0.1.4...v0.1.5
[0.1.4]: https://github.com/xndrpr/arclight/compare/v0.1.3...v0.1.4
[0.1.3]: https://github.com/xndrpr/arclight/compare/v0.1.2...v0.1.3
[0.1.2]: https://github.com/xndrpr/arclight/compare/v0.1.1...v0.1.2
[0.1.1]: https://github.com/xndrpr/arclight/compare/v0.1.0...v0.1.1
[0.1.0]: https://github.com/xndrpr/arclight/releases/tag/v0.1.0
