# Architecture

Arclight is one Swift package with five production targets and one test target. The same `arclight` executable is the editor app, the MCP server
and the command-line renderer; which one runs depends on its arguments.

```
                      ┌──────────────────────── arclight (CLI entry point) ────────────────────────┐
                      │   no args / open        mcp                 render, export, validate, …    │
                      └──────┬──────────────────┬────────────────────────┬─────────────────────────┘
                             ▼                  ▼                        │
                      ArclightEditor       ArclightMCP                   │
                      (SwiftUI/AppKit)     (JSON-RPC on stdio)           │
                             └─────────┬────────┘                        │
                                       ▼                                 ▼
                                  ArclightCore: model, schema, evaluator, renderer, export, library
```

`ArclightEditor` and `ArclightMCP` both depend on `ArclightCore` and never on each other. Core and MCP share [ArclightPrompts](../Prompts/README.md), a SwiftPM resource library for the director, guide and reviewers. The test target, `ArclightCoreTests`, depends on all four libraries.

The director reads [Identity](../Prompts/Constitution/Identity.md) and [Principles](../Prompts/Constitution/Principles.md) once at startup. [Practice](../Prompts/Practice) supplies knowledge, skills and examples on demand. [Runtime](../Prompts/Runtime) handles the editor, providers and independent review. Personal experience stays outside the resource bundle.

The standalone CLI needs `Arclight_ArclightPrompts.bundle` next to its executable. The signed app includes it under `Contents/Resources`. Use `arclight prompts list` to inspect available topics.

## First read

Start at [main.swift](../Sources/Arclight/main.swift). With no arguments it opens the welcome window. The same switch routes CLI commands and the MCP server. To follow one edit through the app, read these files in order.

1. [EditorApp](../Sources/ArclightEditor/App/EditorApp.swift) starts AppKit. [AppDelegate](../Sources/ArclightEditor/App/AppDelegate.swift) opens a project and [EditorWindowController](../Sources/ArclightEditor/App/EditorWindowController.swift) hosts the SwiftUI [EditorView](../Sources/ArclightEditor/App/EditorView.swift).
2. [EditorDocument](../Sources/ArclightEditor/Shared/EditorDocument.swift) owns the working scene. Its `apply` method runs [SceneOps](../Sources/ArclightCore/Model/SceneOps.swift). The `edit` method records undo and schedules a save. A drag can issue many edits within one gesture.
3. [Document+Persistence](../Sources/ArclightEditor/Shared/Document+Persistence.swift) saves the working copy and polls for external edits. A change from an agent arrives through the project folder.
4. [Document+Workspace](../Sources/ArclightEditor/App/Document+Workspace.swift) saves before switching and resolves the remembered target against the current project. An artboard uses its page’s revision. [Document+Thumbnails](../Sources/ArclightEditor/App/Document+Thumbnails.swift) owns page and artboard operations. The current workspace is stored on the project. Keep any future first-launch preference separate from that saved choice.

## Start with a change

| If you are changing… | Follow this path | Run a focused check |
|---|---|---|
| Text wrapping or styling | [TextLayoutInput](../Sources/ArclightCore/Text/TextLayoutInput.swift) → [TextLayout](../Sources/ArclightCore/Text/TextLayout.swift) → [drawing](../Sources/ArclightCore/Render/Renderer+Text.swift) and [bounds](../Sources/ArclightCore/Model/SceneCritic+Layout.swift) | `swift test --no-parallel --filter TextLayout` |
| A visual warning | [SceneCritic](../Sources/ArclightCore/Model/SceneCritic.swift) → the matching layout, images, motion, space or contrast extension | `swift test --no-parallel --filter SceneCritic` |
| Which chat server receives a turn | [BackendSetup](../Sources/ArclightEditor/AI/Chat/BackendSetup.swift) → [backend construction](../Sources/ArclightEditor/AI/Chat/ChatController+Backend.swift) → [provider HTTP policy](../Sources/ArclightCore/Support/ProviderHTTP.swift) | `swift test --no-parallel --filter 'ProviderBoundary\|BetaChat'` |
| Which context survives a chat retry | [Turn](../Sources/ArclightEditor/AI/Chat/ChatController+Turn.swift) → [events](../Sources/ArclightEditor/AI/Chat/ChatController+Events.swift) → [transcript](../Sources/ArclightCore/Chat/ChatTranscript+Persistence.swift) | `swift test --no-parallel --filter 'ChatTurnLifecycle\|ChatTranscript'` |
| Moving a layer or subtree | [Layer edits](../Sources/ArclightEditor/Layers/LayerTree+Edits.swift) → [node operations](../Sources/ArclightCore/Model/SceneOps+Nodes.swift) → [hierarchy](../Sources/ArclightCore/Model/NodeHierarchy.swift) | `swift test --no-parallel --filter 'LayerMove\|SceneOpsHierarchy\|NodeHierarchy'` |
| How a clip sounds after a drag | [SoundClipDrag](../Sources/ArclightEditor/Timeline/SoundClipDrag.swift) → [SceneMix](../Sources/ArclightCore/Audio/SceneMix.swift) → [project timing](../Sources/ArclightCore/Export/ProjectTimeline.swift) | `swift test --no-parallel --filter 'SoundClip\|PerformanceEditing\|StudioRevision'` |
| Sound library matching and imports | [Search](../Sources/ArclightCore/Audio/FoleyLibrary.swift) → [catalog import](../Sources/ArclightCore/Audio/SoundLibrary+Import.swift) → [asset installation](../Sources/ArclightCore/Model/ProjectStore+Assets.swift) | `swift test --no-parallel --filter 'SoundLibrary\|SoundImport\|StudioLibrary'` |
| A generated sound effect | [Preset defaults and descriptions](../Sources/ArclightCore/Audio/SoundSynth.swift) → [dispatch](../Sources/ArclightCore/Audio/SoundSynth+Presets.swift) → acoustic, cinematic or signal renderer | `swift test --no-parallel --filter 'SoundSynth\|AudioAITests'` |
| Which frames a cut review shows | [Frame grid](../Sources/ArclightMCP/ReviewFrameGrid.swift) → [sheets](../Sources/ArclightMCP/Tools+RenderFrames.swift) → [cut review](../Sources/ArclightMCP/Tools+CutReview.swift) | `swift test --no-parallel --filter 'CutReview\|DraftReview'` |
| What an audio review uploads | [Tool and approval](../Sources/ArclightMCP/Tools+AudioReview.swift) → [clip preparation](../Sources/ArclightMCP/AudioReview/AudioReviewPreparer.swift) → [upload](../Sources/ArclightMCP/AudioReview/AudioReviewUpload.swift) | `swift test --no-parallel --filter AudioReview` |

Keep new behavior in the narrowest target that owns it. A renderer or model test should run without opening
the editor. A tool test can inject a temporary project, a permission decision and a mock network session.
The editor and MCP server communicate over stdio, so changes that cross that boundary need a protocol test too.

## Module map

### ArclightCore (`Sources/ArclightCore`)

The engine. No UI code; everything the editor, the MCP server and the CLI share.

| Folder | What's in it |
|---|---|
| `Model/` | `Scene`, `Node` and `Prop` (the JSON model), `SceneOps` (every edit, as atomic operations), `ProjectStore` (a project folder on disk: load, save with revisions, history), `Validation`, `Doctor` (`project_check` / `arclight check`), `ActivityLog`, `Notes`, `AgentPresence`, `Outline` (compact scene text for agents) |
| `Schema/` | The single description of every layer type and property: `SchemaNodes` (layer types), `SchemaScene` (scene settings), `SchemaObjects` (nested objects), `SchemaTypes`, plus `SchemaCheck` (validation against it), `Schema+Docs` (generates `docs/scene-format.md`) and `Schema+Summary` (one-line layer summaries) |
| `Animation/` | `Evaluator` (scene + time → resolved layers: keyframes, expressions, theme tokens, parenting), `Easing`, `Color`, `Matrix` |
| `Script/` | `ExprEngine`: JavaScript expressions on JavaScriptCore (`wiggle`, `smoothstep`, markers, repeater stats) |
| `Render/` | The Metal renderer, including `RenderSetup`, `Renderer+Frame` (the frame pipeline), `+World` (3D floor and repeaters), `+Cones`, `+Shapes`, `+Text`, `+Image`, `+Effects`, `LayerCompositor`, `+Post`, `+Bounds`; `Camera`, `Instancer` (repeater layout), `SVGPath`, `SymbolRaster`, `Shaders` (compiled at runtime), `ImageEncoding`, `ContactSheet` |
| `Text/` | `TextLayout`: glyph layout and the glyph atlas |
| `Export/` | `ExportPlan` validates the destination geometry and maps frames. `Exporter` drives the render. `MovieEncoder` and `MovieMux` handle video encoding and audio muxing. `StillExporter` writes stills. |
| `Audio/` | Decoding, synthesis, effects, speech analysis, per-scene mixing and the joined project soundtrack |
| `Library/` | Symbol packs (`Symbols`, `ChessPack`), templates (`Templates`, `BuiltInTemplates`), `ThemePresets`, `AssetWriter` (`symbol_save` / `asset_write`), `SymbolPreview` |
| `Generate/` | Image and model providers, model catalogs, credential lookup and generation logs |
| `Model3D/` | GLB parsing, mesh loading and 3D geometry |
| `Chat/` | `ChatTranscript` and `ChatSettings`, prompt construction, API and CLI backends, streaming codecs and the stdio client |
| `Support/` | Small shared pieces: `AppPaths`, `JSONFormat` (`JSONFile`, `JSONL`), `Timestamp`, `Format`, `ChangeSource`, `Version`, `ProjectLayout`, `AssetPath`, `URL+ExpandingPath` |

### ArclightMCP (`Sources/ArclightMCP`)

The MCP server that `arclight mcp` runs: JSON-RPC 2.0 over stdio, one process per agent session.

| File | What's in it |
|---|---|
| `Server.swift` | The protocol loop, tool dispatch and the current project |
| `Tools.swift` | Collects the tool groups below |
| `Tools+Project.swift` | `guide`, `project_create`, `project_open`, `project_get`, `project_update`, `theme_set`, `font_list` |
| `Tools+Scene.swift` | `scene_create`, `scene_get`, `scene_apply`, `scene_delete` |
| `Tools+Output.swift`, `Tools+RenderFrames.swift`, `Tools+AssetImport.swift` | `export`, `render_frames`, `asset_import` |
| `Tools+Library.swift` | `template_list`, `template_instantiate`, `template_save`, `project_check`, `asset_write`, `symbol_save`, `symbol_list` |
| `SVGMarks.swift` | Expands bounded numeric repeats in inline `asset_write` SVG before rasterisation. The scene stores a normal image layer. See `guide("marks")`. |
| `Tools+Themes.swift` | `theme_presets`, `theme_apply`, `theme_preset_save` |
| `Tools+Editor.swift` | `editor_state`, `note_list`, `note_resolve`, `history` |
| `Tools+Audio.swift`, `Tools+AudioPlacement.swift`, `Tools+SoundGeneration.swift` | Audio sources and providers, clip placement and generation |
| `Tools+AudioAnalysis.swift`, `Tools+MixCheck.swift`, `Tools+AudioListen.swift` | Measurements, mix checks and listening to a range |
| `Tools+Score.swift`, `Tools+SoundPhrase.swift`, `Tools+SoundBridge.swift`, `Tools+SoundPrinting.swift` | Score and phrase tools, transitions and saving rendered sound |
| `Tools+AudioReview.swift`, `AudioReview/` | Audio review input validation, clip preparation, consent and upload |
| `Tools+Generate.swift`, `Tools+ImageEditing.swift`, `Tools+ImageProviders.swift`, `Tools+Style.swift` | Image generation, editing, provider selection, references and style settings |
| `Tools+Shared.swift`, `ToolSupport.swift` | Validated saving, schema helpers, `ToolError` |
| `Server+Activity.swift`, `Server+Presence.swift` | Logging each call to the project's activity feed; keeping this session's presence file up to date |
| `Guide.swift` | The `guide` tool's text. Layer and scene references are generated from the schema; workflow, animation, ops, export and recipes are written by hand |

### ArclightEditor (`Sources/ArclightEditor`)

The SwiftUI and AppKit editor, one folder per area of the window.

| Folder | What's in it |
|---|---|
| `App/` | App lifecycle (`EditorApp`, `AppDelegate`, `EditorWindowController`, `MainMenu`, `KeyCommands`), the window layout (`EditorView`, `TopBar`, `LeftSidebar`, `ScenesSidebar`), `WelcomeView`, `ExportSheet`, `InstallHelp`, `Shortcuts`, `Settings/`, and the off-screen development tools `Snapshot`, `Offscreen` and `ClickProbe` |
| `Canvas/` | The Metal viewport (`Viewport`, `MetalCanvas`, `ViewportState`), the transform gizmo (`GizmoOverlay`, `GizmoSession`, `GizmoLayout`), guides, `CanvasToolbar`, `Document+Canvas` |
| `Timeline/` | `Timeline`, `Tracks`, `Ruler`, `TransportBar`, keyframe editing, the audio lane and playback, `Document+Timeline`, `Document+Playback` |
| `Layers/` | The layer list (`LayerList`, `NameRow`, `LayerTree`, `LayerThumbs`), `AddLayerMenu`, `Document+Layers` |
| `Inspector/` | The schema-driven inspector (`Inspector`, `LayerInspector`, `SceneInspector`, `FieldRow`, `Controls`), paint, font, easing and expression fields, the theme editor and popover |
| `Library/` | Templates, symbols and assets (`TemplateGallery`, `AssetsPanel`, `SymbolMenu`, `NewProjectView`, `SaveTemplateSheet`) |
| `Activity/` | The activity feed, notes, revision history (`HistoryPanel`) and the change flash overlay |
| `AI/` | The floating AI panel (Chat and Activity tabs; the chat in `AI/Chat/`), agent status and rows, `AgentMonitor` (reads presence files), `ConnectGuide` (how to connect an agent) |
| `Shared/` | `EditorDocument` (the open project: working copy, undo, autosave, reloading from disk) and its `Document+Persistence` / `Document+Selection` extensions; `Theme` (the `UI` tokens), `AppTheme`, `Preferences` (`Pref`), `AppNotifications`; shared components and interaction fixes (`BaseComponents`, `BaseControls`, `HitArea`, `Interaction`, `LocalEventMonitor`, `WindowChrome`, `ClickTrace`) |

### arclight (`Sources/Arclight/main.swift`)

Argument parsing and the commands: `open`, `render`, `export`, `mcp`, `validate`, `check`, `info`, `new`, `docs`,
`snapshot`, `clickprobe`, `--version`. With no arguments, or a project path, it starts the editor.

## Data flow

### From a project on disk to a video

```
 Name.arclight/                ProjectStore             Evaluator                 Renderer           Exporter
 project.json, scenes/*.json ─▶ Project + [Scene] ──────▶ resolved layers at T ───▶ frame (Metal) ───▶ MP4 / MOV / PNGs
 assets/, fonts/, symbols/      (load, save, history)    (keyframes, expressions,  (3D, 2D, post)     (+ audio mux)
                                                          tokens, parenting)
```

- **A frame is a pure function of time.** `Evaluator` resolves a scene at time T; nothing carries over between frames,
  so the viewport, scrubbing, `render_frames`, `arclight render` and export always agree.
- **The renderer** draws the 3D world (camera, floor, repeaters, lights, fog) with depth of field and optional
  motion-blur accumulation, then the 2D layers, then bloom, grading, vignette, grain and fades, and outputs sRGB.
  Colours are linear and premultiplied internally.
- **The schema** is the one description of every property: the inspector draws its rows from it, the validator checks
  scenes against it, and the MCP guide and `docs/scene-format.md` are generated from it.

### Cuts and sound

[`ProjectTimeline`](../Sources/ArclightCore/Export/ProjectTimeline.swift) rounds each shot up to a whole
number of frames. The frame at a cut belongs to the incoming shot. Use the resulting frame starts for joined
exports, previews and review ranges. Summing the unrounded durations first can move later cuts by several frames.

[`SceneMix+Window`](../Sources/ArclightCore/Audio/SceneMix+Window.swift) reads only the required part of a
long source. Keep fades and ducking on the original clock when the range starts inside a clip.
[`AssetRevision`](../Sources/ArclightCore/Support/AssetRevision.swift) identifies the source on disk for
playback, analysis, rendering and pending edits. A replacement can keep the old path and modification time.
Use `FileStamp.version` for display caches, which may reuse a lookup for half a second during playback.
Pending edits check a fresh revision. Export freshness uses `FileStamp.of` for chronological comparisons.

### Agent, project folder and editor

```
  AI agent ──stdio JSON-RPC──▶ arclight mcp ──SceneOps / ProjectStore──▶ project folder ◀── EditorDocument (editor)
                                    │                                     │  scenes/, .history/        │  polls every 0.5 s,
                                    │                                     │  .arclight/activity.jsonl  │  autosaves 0.4 s after
                                    │                                     │  .arclight/notes.json      │  an edit
                                    │                                     │  .state.json ──────────────┘  (selection, time)
                                    └── presence: ~/Library/Application Support/Arclight/agents/<pid>.json
                                                                           editors/<pid>.json ◀── editor
```

- **One model, three front ends.** The editor, the MCP server and the CLI all edit scenes through `SceneOps` and save
  through `ProjectStore`. A save bumps the scene's `rev`, writes a snapshot to `.history/`, and is refused if it was
  based on an older revision. Cooperating processes lock the project directory and compare the stored record
  with the version on disk before committing. External programs can ignore this advisory lock. A failed save
  leaves the editor draft open for retry or recovery as a separate copy.
- **Live reload.** `EditorDocument` checks directory timestamps every 0.5 seconds and scans files at least every five seconds while idle. When a scene changes on disk it diffs the change,
  pushes the old version onto the undo stack, flashes the changed layers and says who made the change.
- **Activity.** The MCP server logs every tool call to `.arclight/activity.jsonl` with the revision before and after;
  the editor logs its own saves there too. The AI panel's activity feed shows both, and "revert" restores the
  revision from before a change as a new revision.
- **Presence.** Each `arclight mcp` process keeps a small file in `agents/` (client name, current tool, project); the
  editor's `AgentMonitor` reads them to show who is connected and what they are doing. The editor writes `editors/`
  files and `<project>/.state.json` (current scene, selection, playhead), which `editor_state` reports to the agent.
- **In-app chat.** The editor uses the same MCP protocol as external agents. API backends use
  `MCPStdioClient` to run project tools. CLI backends configure the agent to use the project server.
  Transcripts live in `.arclight/chats/` and attachments in `.arclight/chat-files/`.
- **Notes.** Notes the user leaves for the agent are stored in `.arclight/notes.json`, pinned to a layer and a time;
  the agent reads them with `editor_state` / `note_list` and answers with `note_resolve`.

### Chat connection lifetime

1. `ChatController.noteBackendSwitch()` resolves a `BackendConnection` before recording the turn. The destination
   fingerprint scopes raw conversation history to the server. A server change clears the raw history and session.
   The next turn can still include a bounded conversation summary.
2. `BackendSetup` captures the credential and prior session state. `BackendIdentity` compares only the selected
   connection, effort and credential digest. The digest stays in memory. Transcript growth does not invalidate a client.
3. `ChatController+Backend` creates the transport. `ChatController+Approvals` scopes grants to a turn.
   `APIToolBatch` runs the API backend's tool calls in order and accounts for unanswered calls on cancellation.
   Never retry a project write automatically after a lost response because it may already have committed.
4. `ChatController+Turn` drains the last batch from `ChatController+Events` before recording the context
   that reached the author. An unavailable review in that batch means the next turn needs the full context.
   `ChatTranscript+Persistence` bounds saved history, and `ChatItemIDs` repairs legacy item references on load.

### Rendering and diagnostics

Build `NodeHierarchy` for one immutable layer list. Rebuild it after a structural edit. Its indices belong
to the original order. In the renderer, each sibling list owns its clipping base. An isolated group can
reuse textures internally, so keep its children’s clipping state separate from the parent’s.

`TextLayoutInput` resolves the font, formatting, runs, wrapping and alignment once per layout request.
The renderer uses that value as a dictionary key. The critic constructs the same value for measuring text.
Add layout-affecting fields there so the cache and the measurements stay consistent.

`SceneCritic.analyze` evaluates the scene at a bounded set of times and shares samples between checks.
Use the existing per-analysis state for deduplication. Image resolution checks need the project assets directory.
Pixel contrast checks need rendered frames. A clean report covers only the supplied inputs and sampled times.

## Ownership and error handling

- The editor, CLI and MCP use `ProjectStore` for scene and thumbnail mutations. A directory lock coordinates
  cooperating processes. Keep the revision check and commit together. Propagate write errors to the caller and
  preserve the draft. Rebuildable indexes and caches may fall back to their source data.
- [`FileInstall`](../Sources/ArclightCore/Support/FileInstall.swift) publishes completed files on the same
  volume. Select fail, number or replace at the call site. Exclusive rename handles a name taken by another
  writer between staging and publication. This makes a single rename atomic. Multi-file edits still need
  the project lock and explicit rollback.
- `ProjectStore.withInstalledAssets` assigns final names and saves dependent metadata inside that lock.
  Stage copies and renders first. A sound import that fails to append its credit removes only its newly
  installed file. The commit callback must use the existing lock and avoid calling a locking store method.
- `ActivityMonitor` owns the activity cursor and recent entries. `EditorDocument` coordinates refreshes.
  `ChatPersistence` queues writes in order and retains the latest failed operation per file until retry or discard.
- `AuthorizationPolicy` owns MCP decisions. Only the running stdio server enables native prompts. Tests inject
  decisions. Bind the policy before passing a provider into asynchronous work. Each billable submission checks
  permission immediately before sending, including fallback models. Agent arguments never grant approval.
- `ProviderHTTP` applies the transport rules for authenticated API traffic. Keep queue polling and result
  requests on the configured origin. Fetch generated media separately without the queue key. The audio review
  tool prepares one immutable upload for both the approval prompt and the network request.
- `CleanProject` builds an allowlist from the typed project records and shared `MediaInventory`. Export rechecks
  the reviewed manifest under a read lock and installs a staged folder without overwriting a destination.
  Scene data and embedded metadata are still user content. The export does not redact them.

## Where to add X

| To add… | Start here | Also touch |
|---|---|---|
| A property on a layer | `ArclightCore/Schema/SchemaNodes.swift` | the drawing code in `Render/Renderer+*.swift`; tests; `arclight docs --out docs/scene-format.md` |
| A scene setting or look effect | `Schema/SchemaScene.swift`, `Schema/SchemaObjects.swift` | `Render/Renderer+Post.swift` or `Renderer+Frame.swift` |
| A layer type | `Schema/SchemaNodes.swift` | `Schema+Summary.swift`, `Model/Validation.swift`, `Render/Renderer+Frame.swift`, `Renderer+Bounds.swift`, a `Renderer+<Type>.swift`, `ArclightEditor/Layers/AddLayerMenu.swift` |
| An expression helper | `ArclightCore/Script/ExprEngine.swift` | `ExprEngineTests.swift`; the animation topic in `ArclightMCP/Guide.swift` |
| A scene operation (for `scene_apply` and the editor) | `ArclightCore/Model/SceneOps.swift` | the ops topic in `Guide.swift` |
| A project check | `ArclightCore/Model/Doctor.swift` | `DoctorCharacterizationTests.swift` |
| An export format | `ArclightCore/Export/Exporter.swift` (`ExportFormat`) | `ArclightEditor/App/ExportSheet.swift`, the `export` tool in `ArclightMCP/Tools+Output.swift`, the CLI in `Sources/Arclight/main.swift` |
| An MCP tool | the matching `ArclightMCP/Tools+<Group>.swift` | `Guide.swift`; a test; re-record `Scripts/verify.sh --record --only mcp` |
| A CLI command | `Sources/Arclight/main.swift` (`usage` and the `switch`) | README "Command line" |
| A built-in template, theme preset or symbol | `ArclightCore/Library/BuiltInTemplates.swift`, `ThemePresets.swift`, `Symbols.swift` | `TemplateTests.swift`, `ThemePresetTests.swift`, `SymbolTests.swift` |
| An editor panel or sidebar tab | `ArclightEditor/App/LeftSidebar.swift`, `App/Settings/`, `Inspector/` | a `Document+<Area>.swift` for its logic, `Shared/Preferences.swift` for settings, a `--panel` case in `App/Snapshot.swift` |
| A menu item or shortcut | `ArclightEditor/App/MainMenu.swift`, `App/KeyCommands.swift` | `App/Shortcuts.swift` (the shortcuts sheet) |
| A UI colour or shared control | `ArclightEditor/Shared/Theme.swift` (`UI`), `Shared/BaseComponents.swift`, `Shared/BaseControls.swift` | |
| A path outside projects | `ArclightCore/Support/AppPaths.swift` | |
| An example project | `Examples/<name>.arclight` | `Examples/README.md`; `Scripts/screenshots.sh` if it should appear in the README |

See [CONTRIBUTING.md](../CONTRIBUTING.md) for step-by-step versions of the most common ones and the conventions to
follow.
