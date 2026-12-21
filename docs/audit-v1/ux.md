# Arclight v1 · Editor experience audit

[Release decision and prioritized backlog](README.md) · [Verification results](verification.md)

**Recommendation.** Preserve the canvas-first layout. A creator should be able to see what will change, undo it safely and trust what the exported file will contain. The biggest risks are commands that affect the wrong object, recovery that changes the sequence, and delivery controls that can report the wrong outcome. Fix these before adding workspaces.

**Evidence.** This appendix examines the 0.1.10 beta source, tests, guides and repository screenshots at `c94a5c2`. App and test sources match tag `v0.1.10-beta`. The two main screenshots are from the beta preparation commit. The [AI screenshot](../assets/ai-panel.jpg) predates it and illustrates space pressure only. The primary review is static, supplemented by a separate fixture capture for U11. Command routing, timing and accessibility predictions require an instrumented Mac pass. No interviews, observed failure rates or VoiceOver results are claimed here. Ratios below are calculated from source colors. All acceptance thresholds are proposals.

**Use with the [feature audit](features.md).** U2–U3 and U10 describe the interface for F01, F02 and F07. U5 covers F06. U9 covers F08 and F09. Treat those as shared work items when estimating the release.

| Priority | Decision | Acceptance evidence |
|---|---|---|
| P0 | Block stable release on accidental edits, unsafe replacement, false completion and misleading recovery | Exercise the exact paths U1–U5 on disposable projects. Verify files, UI and reopened state together. If a risky action cannot be repaired, disable that action and remove its promise. |
| P1 | Finish the default create, navigate, review and export journey, including keyboard and accessible alternatives | U6–U12 pass at minimum and typical window sizes, with chat off and on. |
| P2 | Tune density and expert speed after observing creators | Trial U13 with repeat users. Defer broad redesign, additional skins and new workspaces. |

## What to preserve

- **The artwork dominates.** Neutral chrome and one conspicuous Export button work in both primary appearances. Movable boundaries, Viewer Only and Cinema give people room to inspect motion. Keep the current layout recognizable.
- **One editing model for hand and AI.** A layer can be selected, inspected, animated, referenced at a time and revisited in History. Preserve the [time-stamped note](../../Sources/ArclightEditor/AI/Chat/Document+Chat.swift#L31-L44), [revision thumbnails](../../Sources/ArclightEditor/Activity/HistoryPanel.swift#L85-L109) and [clean project review](../../Sources/ArclightEditor/App/CleanProjectExport.swift#L17-L39). The latter is a useful pattern for other consequential actions.
- **A path from simple to precise.** Defaults favor offline editing. [Essentials and All properties](../../Sources/ArclightEditor/Inspector/LayerInspector.swift#L21-L44), searchable fields, editable presets, waveform lanes, snapping, explicit END hatching and shuttle controls can serve beginners and experts together. Improve the transitions between them.
- **There is already a recovery foundation.** The [persistent save/reload warning](../../Sources/ArclightEditor/App/EditorView.swift#L67-L91), [close guard](../../Sources/ArclightEditor/App/EditorWindowController.swift#L45-L57), active media filters and searchable shortcut reference deserve refinement and regression tests.

### What the screenshots show

[![Night Watch in Arclight’s dark editor with the light-cone inspector open](../assets/hero.jpg)](../assets/hero.jpg)

**Night Watch, 1600 × 1000.** The image commands attention and the title, canvas and transport line up cleanly. The scene and project have identical labels. The left rail has a single scene and a permanent instructional paragraph. In the timeline, Camera and Look consume two rows above the first content group. The inspector shows `light-cone`, but the visible rows show grasses. A user looking for the selected keyframes has to connect those views. The screenshot establishes the state, not the sequence that produced it.

[![Still Life in Arclight’s light editor with the model inspector open](../assets/editor-light.jpg)](../assets/editor-light.jpg)

**Still Life, 1600 × 1000.** The model name is already shortened to “rang…inder” at a generous window width. The source value is clipped and the two-line schema description ends in an ellipsis. A cluster of compact icon actions competes with the selection name. The canvas is attractive and the time readout is legible, but inactive diamonds, duration, frame information and control boundaries need stronger contrast. Fix these shared components across themes before changing the visual identity.

## P0 · Prevent surprises that cost work

### U1 · A panel shortcut can edit a layer, and Cut can remove an uncopied sound

**Source trace.** The [local monitor](../../Sources/ArclightEditor/App/AppDelegate.swift#L34-L41) passes events through [routing](../../Sources/ArclightEditor/App/KeyCommands.swift#L22-L44). Outside text editing, Command with Option bypasses the ordinary command branch. The [Motion handler](../../Sources/ArclightEditor/App/KeyCommands.swift#L130-L174) excludes Control but accepts those remaining modifiers for several letter commands. Compare [File and View](../../Sources/ArclightEditor/App/MainMenu.swift#L35-L49) and [panel shortcuts](../../Sources/ArclightEditor/App/MainMenu.swift#L82-L95).

| Test with Motion editor focused | Advertised behavior | Code path to rule out |
|---|---|---|
| Select a layer at two seconds, press ⌥⌘I | Toggle Inspector | The I handler [writes the layer in point](../../Sources/ArclightEditor/Shared/Document+Selection.swift#L57-L61). |
| Press ⌥⌘L and ⌥⌘N separately | Toggle left sidebar, open new scene from template | L shuttles forward and N toggles snapping. |
| With built-in chat enabled, press ⇧⌘A | View menu and chat controls advertise Chats Window | [Command dispatch](../../Sources/ArclightEditor/App/KeyCommands.swift#L108-L126) deselects, as does the [shortcut guide](../../Sources/ArclightEditor/App/Shortcuts.swift#L60-L69). |
| Click a sound, then ⌘X and ⌘V | A valid cut and paste, or a disabled command | [Sound selection](../../Sources/ArclightEditor/Timeline/SoundsLane.swift#L161-L172) clears layer IDs. [Copy returns early, Cut still calls Delete](../../Sources/ArclightEditor/Shared/Document+Selection.swift#L82-L106), which [removes the sound](../../Sources/ArclightEditor/Shared/Document+Selection.swift#L7-L19). The previous clipboard survives. Scene audio has the [same selection shape](../../Sources/ArclightEditor/Timeline/AudioLane.swift#L196-L205). |
| Select keyframes and press ⌘C, ⌘X or ⌘V | Work on the focused keys | The command branch targets layers. Keyframe copy and paste are [context-menu operations](../../Sources/ArclightEditor/Timeline/KeyMenu.swift#L24-L32) using a [separate clipboard](../../Sources/ArclightEditor/Timeline/Document+Timeline.swift#L49-L65). Delete and nudge already check timeline focus. |

**Repair.** Immediately reject unhandled Command chords in the plain Motion handler. Use exact modifier matching. Give ⇧⌘A one meaning per focus context and update the other binding everywhere. Make Cut fail closed unless the intended selection was successfully copied. Disable sound Cut until it can round-trip. Introduce a small shared command table for key, modifiers, context, title, availability and handler. Use it for menu validation, help and event routing. Prioritize sheets and native text input, then focused keyframes, sound, layers and workspace. Label the Edit menu with the actual target, such as “Copy 3 Keyframes”.

**Pass.** Send actual window events as well as direct handler tests. Check focus, selected IDs, layer timings, audio, pasteboard type, playback and undo count before and after. Include text editing, input methods, renaming, detached chat, a second project window, held keys and both workspaces. A view command creates zero project revisions. Unsupported Cut preserves the object and pasteboard. A successful Cut restores the same object type and timing on Paste.

### U2 · Existing deliverables can be removed before replacements succeed

[Movie export](../../Sources/ArclightCore/Export/Exporter.swift#L101-L108) removes its destination before writer startup. [PNG sequence export](../../Sources/ArclightCore/Export/Exporter.swift#L270-L290) strips two extensions and removes the entire resulting directory first. The [sheet](../../Sources/ArclightEditor/App/ExportSheet.swift#L132-L161) shows a folder and derives names automatically. The risk includes unrelated files in an existing directory, failed exports, cancellation and names that differ only after a dot.

**Repair.** List the exact final filenames or directory, with editable base name and conflict count, before starting. Offer Keep Both by default, explicit Replace for a known prior output, and Cancel. Never remove an arbitrary existing folder. Stage beside the destination and verify the result before committing. Preserve old bytes on failure and only clean up artifacts owned by the current operation. Apply the storage guarantee to every export entry point. Include current-frame PNG and still artboards in collision tests.

**Pass.** Prepopulate a movie and a sequence directory with identifiable files. Exercise duplicate names, dotted names, two jobs, cancellation, failed rendering, failed audio and insufficient space. Compare a before/after file inventory and hashes. No pre-existing file changes without explicit replacement. Test through the UI with disposable output directories only.

### U3 · Job state can diverge from the visible result

[Running is calculated from progress](../../Sources/ArclightEditor/App/ExportSheet.swift#L5-L19). The writer sends [final frame progress](../../Sources/ArclightCore/Export/Exporter.swift#L149-L166) before [finishing and mixing audio](../../Sources/ArclightCore/Export/Exporter.swift#L201-L232). The [footer](../../Sources/ArclightEditor/App/ExportSheet.swift#L132-L154) keeps Save current frame enabled. Its [completion](../../Sources/ArclightEditor/App/ExportSheet.swift#L182-L198) writes to the same results and progress. A second export can become available while the first is unfinished. [Separate-file output](../../Sources/ArclightEditor/App/ExportSheet.swift#L230-L257) accumulates successful paths locally and publishes only at the end. Quit [checks saves and chats](../../Sources/ArclightEditor/App/AppDelegate.swift#L62-L67) without an explicit export guard.

**Repair.** Give each job an immutable plan, identity and states for checking, rendering, finishing audio, finalizing, cancelling, completed, partial and failed. Frame percentage is subordinate to the current phase. Lock the current plan while active. Disable competing writes initially. Keep Hide, show progress and restore the same job from the toolbar. Offer Wait or Cancel and Quit on termination. Publish completed files individually and preserve their Finder links after a later failure. The cancellation promise must match what the writer can clean up.

**Pass.** Delay audio finalization after the last frame, hide and reopen, press Return repeatedly, request a still and attempt to quit. Exactly one writer owns the destination. Fail file two of three and display the one completed file, failure reason and retry scope. No stale callbacks can overwrite a newer result.

### U4 · Recovering a draft can alter the final program, and deletion has no visible safety net

“Save a copy” [creates a regular scene or thumbnail in the same store](../../Sources/ArclightEditor/Shared/Document+Persistence.swift#L59-L86). A normal recovered scene qualifies for [ordered scenes](../../Sources/ArclightCore/Model/ProjectStore.swift#L122-L124) and hence all-scene output. This also leaves a user with an unwritable project trying to save to the same location. [Delete in the scene menu](../../Sources/ArclightEditor/App/ScenesSidebar.swift#L131-L140) calls [delete and switch](../../Sources/ArclightEditor/App/Document+Scenes.swift#L53-L59). [The file is removed](../../Sources/ArclightCore/Model/ProjectStore.swift#L271-L280), and [switching resets scene undo](../../Sources/ArclightEditor/App/Document+Scenes.swift#L17-L25). Old history files may remain, but the ordinary current-scene History panel offers no deleted-scene browser. Thumbnail [page deletion](../../Sources/ArclightEditor/App/ThumbnailsSidebar.swift#L55-L62) needs the same protection.

**Repair.** For conflicts, show both revision IDs and offer Compare, Keep as Draft and Save Elsewhere. Keep recovered drafts out of scene order, joined audio timing and clean copies until explicitly promoted. Make drafts findable after reopening. If recovery outside the project cannot include all referenced assets, state this before saving. Give scene/page deletion reversible project-level semantics with the original ID, order and history. At minimum, confirm by name and preserve a restorable copy. Distinguish whole-page history from [restoring one artboard](../../Sources/ArclightEditor/Shared/Document+Persistence.swift#L192-L208).

**Pass.** Cause two writes from one revision and then a read-only-folder error. Recover both versions, reopen, export all, and verify the original duration, order and soundtrack. Delete the active and an inactive scene, restore each, repeat after relaunch, and compare IDs and revisions.

### U5 · A chat rewind can claim success after a partial or failed restore

The [chat-only welcome message](../../Sources/ArclightEditor/AI/Chat/ChatEmptyState.swift#L23-L32) promises every edit can be undone in Activity, but [Activity is gated by external-agent visibility](../../Sources/ArclightEditor/AI/AIPanel.swift#L111-L139). Its [revert action](../../Sources/ArclightEditor/Activity/ActivityRow.swift#L90-L98) requires a prior scene revision. A [chat checkpoint](../../Sources/ArclightEditor/AI/Chat/Document+Chat.swift#L46-L70) stores scene revision IDs only. Reverting can roll back later manual work in any changed checkpoint scene. New scenes, deleted scenes, project settings, assets and thumbnail changes are outside that restore loop. Snapshot availability is finite, with a [200-revision limit](../../Sources/ArclightCore/Model/ProjectStore.swift#L174-L201).

[The confirmation](../../Sources/ArclightEditor/AI/Chat/ChatRows.swift#L186-L205) does mention scenes. But [the result and inline edit path](../../Sources/ArclightEditor/AI/Chat/ChatController+History.swift#L5-L51) interpret an empty list as no changes or continue to trim later messages and resend. A failed pre-save can return that same empty list. An open-scene restore can be counted before success is known.

**Repair.** Put “Review changes” on each modifying turn. Show affected scene names, preview pair at the same frame, touched layers, intervening human edits, excluded changes and unavailable snapshots. Label the action “Restore selected scenes to before this message”. Default to preserving intervening edits. Return typed outcomes per scene. Keep later messages and block automatic resend when restore is incomplete. Offer “Send as a new message” for users who only want a correction. Make the same review reachable without enabling external agents.

**Pass.** Use an offline fixture with two scenes, a new scene, a theme change, a later hand edit, a missing snapshot and a save conflict. No unreviewed manual edit changes, no success on failure, no transcript loss and no provider call after failed rewind. A successful restore is a fresh revision with a route back.

## P1 · Finish a creator’s journey

### U6 · Replace the preference tour with a first successful edit

On a clean launch [chat, agents and Script default off](../../Sources/ArclightEditor/App/AppDelegate.swift#L17-L48), then the guide opens. [Quick Start](../../Sources/ArclightEditor/App/ReleaseGuide.swift#L13-L34) takes the user through Workspace, Chat, Style and Script before Edit, even when those extras are disabled. [Welcome](../../Sources/ArclightEditor/App/WelcomeView.swift#L24-L46) has New, Open, Quick Start and empty recents. [New Project](../../Sources/ArclightEditor/Library/NewProjectView.swift#L17-L39) already has a useful template grid and a blank default. The [empty timeline](../../Sources/ArclightEditor/Timeline/Timeline.swift#L165-L180) mentions asking AI even if chat is unavailable.

**Proposed first run.** Show Welcome immediately, preserving direct opens. Put one illustrated “Try Night Watch” action in the empty Recent area. Bundle a read-only source and create a private, editable copy on demand. Let returning users reopen that example from Help. Offer a dismissible, in-context sequence.

1. **Play.** Start the sample at 3.8 seconds and reveal `light-cone`. Space or a visible Play button previews the scene.
2. **Edit.** Highlight Rotation and the keyframe diamond. Ask the user to change the beam angle, play, then undo and redo. Explain whether this edit adds a key.
3. **Deliver.** Offer Save Current Frame or Export Movie, then Reveal in Finder. Explain autosave and link to History.
4. **Optional.** Offer “Continue by hand” and “Set up AI editing”. Skip unrelated provider and Script screens. Include an alternate blank route with Add Text, Add Shape and Import directly on the empty canvas.

**Pass.** A fresh user can complete the edit and reveal a playable movie offline. No provider setup, internet or original example mutation. Opening an existing project lands in that project. Skip stays skipped, and Help can replay the exercise.

### U7 · Connect scene, layer, inspector and timeline

The [timeline](../../Sources/ArclightEditor/Timeline/Timeline.swift#L77-L141) shares a vertical scroller with audio and hides scroll indicators. The [layer list](../../Sources/ArclightEditor/Layers/LayerList.swift#L5-L54) is lazy and filterable. [Activity reveal](../../Sources/ArclightEditor/Activity/Document+Activity.swift#L6-L18) sets the selection and time. There is no corresponding scroll-to-row operation in these views. The [inspector](../../Sources/ArclightEditor/Inspector/Inspector.swift#L5-L68) retains its query across selections, and sections disappear when no fields match. The [header](../../Sources/ArclightEditor/Inspector/Inspector.swift#L78-L96) gives actions fixed space and truncates the name.

**Proposed layout.** Keep a stable top bar with project, current scene, save/check state and Export. Collapse secondary style, script and layout actions into a labeled overflow at tight widths. In the left rail, give [History](../../Sources/ArclightEditor/App/LeftSidebar.swift#L75-L91) text when space permits. Keep layers beside the timeline so tracks and names remain aligned. Put the full selected layer name, parent path and “Reveal in timeline” above the field search. Move the schema paragraph into contextual help. Keep Animate visible and move infrequent destructive layer actions into More.

**Interaction.** Explicit Reveal expands ancestors and scrolls the row and playhead into view. If filtered, offer “Show selected layer” with a reversible filter bypass. Follow selections from canvas, Problems or Activity without scrolling during an active drag. Maintain the user’s vertical position on playback ticks. Provide “No properties match ‘…’ on this layer” and Clear Search. Distinguish a locked parent from a disabled layer in the selection summary. Collapse unused Camera and Look into one scene row in compact mode.

**Pass.** From a collapsed group in Night Watch, find `light-cone` from canvas and from a note. Repeat with an unrelated filter, then restore the filter. In Still Life, identify `rangefinder` without waiting for a tooltip. A nonexistent property query has a visible exit. No automatic scroll jumps during a gesture.

### U8 · Make time and motion controls explain what will happen

[Transport](../../Sources/ArclightEditor/Timeline/TransportBar.swift#L8-L49) defaults to compact, [timecode](../../Sources/ArclightEditor/Timeline/TransportBar.swift#L122-L127) uses hundredths of a second, and the work area controls looping. The [keyframe menu](../../Sources/ArclightEditor/Timeline/KeyMenu.swift#L5-L24) offers 10 easing names while the [inspector](../../Sources/ArclightEditor/Inspector/KeyControls.swift#L64-L87) enumerates [27](../../Sources/ArclightCore/Animation/Easing.swift#L9-L15). [Presets](../../Sources/ArclightEditor/Inspector/LayerInspector.swift#L132-L164) apply on choice, with different [entry and exit placement rules](../../Sources/ArclightEditor/Inspector/AnimationPresets.swift#L139-L146).

- Make the time readout editable with seconds and a frame mode. Show units, current frame and rate together when seeking. Keep the established shuttle, END and overscroll behaviors. State “Loop preview only” near the work area until it can constrain export.
- For a selected key, show a compact row with property, frame, value, and **Ease into this key**. Keep common eases first, add a shared All list and show a curve miniature plus a descriptive name. Preserve the serialized identifiers. Prioritize this over a full graph editor.
- Before applying a preset, show the affected properties, actual start and end, any overlapping keys or expression replacement. Let preview be temporary and reversible with Escape. Preserve a single undo step on Apply.

**Pass.** At 24, 30 and 60 fps, jump to a given frame, create two keys, copy to another layer, nudge by one frame, change easing and undo. Verify exact key times and values. A work area never implicitly changes the deliverable.

### U9 · Keep imports visible and make health checks actionable

[Assets](../../Sources/ArclightEditor/Library/AssetsPanel.swift#L5-L56) initially filters images and audio to In use. Its [import observer](../../Sources/ArclightEditor/Library/AssetsPanel.swift#L82-L88) switches to All when mounted. [File → Import](../../Sources/ArclightEditor/Library/Document+Library.swift#L107-L126) increments a counter and flashes a result. When [Scenes is mounted instead](../../Sources/ArclightEditor/App/LeftSidebar.swift#L41-L58), opening Assets later can start in In use and hide the new unused media. The [Problems indicator](../../Sources/ArclightEditor/App/ProblemsButton.swift#L10-L39) keys its scan to current scene ID, revision and theme. Its [scan](../../Sources/ArclightEditor/App/ProblemsButton.swift#L76-L90) treats store-open failure like an empty result and does not discard stale completions.

**Repair.** Store the latest import result per document, including resolved filenames and error reasons. Provide “Show imported files” and “Add to scene” with a temporary All filter. Call the selector “Image and audio usage” so users know its scope. In Problems show Checking, Checked, Couldn’t check and Stale separately. Refresh on relevant inventory changes, discard cancelled scans and rerun against the export plan. Open the exact scene, layer and file reference. Offer Locate, verify replacement and list other uses before relinking. Distinguish missing dependencies from sampled creative guidance. Avoid blocking delivery on aesthetic opinions.

**Pass.** Import via menu, sidebar and drop while another tab is active. Resolve same-name files, missing audio and a missing image. Make a rapid series of changes during validation. The final status refers to the latest revision and identifies unavailable checks.

### U10 · Use one delivery plan for preview, summary and export

[Canvas playback](../../Sources/ArclightEditor/Canvas/MetalCanvas.swift#L73-L83) uses draft mode and solo IDs. Draft mode uses [one shutter sample](../../Sources/ArclightCore/Render/Renderer+Frame.swift#L25-L35). [Audio playback](../../Sources/ArclightEditor/Timeline/AudioPlayback.swift#L42-L61) follows scene clips at normal speed. [Movie export](../../Sources/ArclightCore/Export/Exporter.swift#L54-L104) resets draft and solo, uses the first scene’s dimensions and rate for a joined video, and rounds frames up per segment. [The sheet](../../Sources/ArclightEditor/App/ExportSheet.swift#L170-L180) uses active-scene fps, aggregate duration and scene clips. The [joined audio path](../../Sources/ArclightCore/Export/Exporter.swift#L205-L231) can also include a project soundtrack and tail.

**Reproducible arithmetic.** Two 1.01-second scenes at 30 fps produce 31 + 31 = 62 frames. The aggregate label predicts 61. With two one-second scenes, first at 24 and second at 60 fps, opening Joined from the second predicts 120 frames. The joined writer schedules 48. Separate exports total 84. These examples follow the formulas, without running an encode.

**Proposed export sheet, in reading order**

| Area | Visible information and controls |
|---|---|
| Scope | Current scene, joined project or separate files first. Show ordered scene names and excluded drafts. State whether the loop range is ignored. |
| Preview | Keep interactive Draft fast. Offer a full-quality frame and a short preview across a cut through the actual render and mix path. Mark solo, transparency, shutter sampling, language and project-only audio differences when applicable. |
| Output | Destination preset with codec and alpha controls. Display effective pixel dimensions, fps, frame count and duration per output. Explain resampling, differing shapes and video versus audio-tail duration before start. |
| Sound | Show scene audio, project tracks, tails, missing clips and explicit silent or image-only output. A one-scene project with a soundtrack must offer an intentional master path or explain its exclusion. The [current sheet](../../Sources/ArclightEditor/App/ExportSheet.swift#L62-L72) only shows scene options for multiple scenes. |
| Destination and commit | Exact paths and collision policy from U2. Separate still export from active movie controls. Keep the primary action, job state and failures visible in a scrollable sheet at minimum height. |
| Result | Open, Show in Finder, per-output status and retry. Validate dimensions, duration and expected streams from the file before declaring success. |

**Pass.** Use the numeric fixtures above, mixed aspect ratios, soundtrack-only projects, tails, a solo layer, active work area, opt-in motion blur, missing sound, transparent ProRes and PNG. Check exact frame counts and presentation times, alpha and expected audio. Undefined or excluded features receive a concrete explanation before writing.

### U11 · Support smaller windows, keyboard use and low vision

[Default widths](../../Sources/ArclightEditor/App/EditorView.swift#L5-L16) are 210, 360 and 420 points. The [fitting algorithm](../../Sources/ArclightEditor/App/EditorView.swift#L203-L234) protects 440 points for the center. With both sidebars, chat begins docking at 440 + 160 + 300 + 320 + 21 = **1,241 pt**. At that threshold, the [250 pt name column](../../Sources/ArclightEditor/Timeline/Timeline.swift#L12-L18) plus a divider leave **189 pt for tracks**. At 1,400 pt with default requests the center can still be 440 pt. The [vertical splitter](../../Sources/ArclightEditor/Shared/Splitters.swift#L5-L24) caps the saved timeline at 700 pt, above the [640 pt minimum content height](../../Sources/ArclightEditor/App/EditorWindowController.swift#L17-L33). Check a tall saved layout restored on a laptop.

**Layout proposal.** Reserve a useful track span and minimum visible stage height before fitting panels. Trial a 320 pt track floor and a 180 pt compact name column, retaining an expandable full name. If widths do not fit, offer a tabbed Inspector/Chat pane or detachable chat and keep the floating option. Preserve user-requested dimensions separately from fitted dimensions. Move Reset Layout from its sole [Appearance location](../../Sources/ArclightEditor/App/Settings/EditorSettings.swift#L38-L50) into View as well. Check compact labels at 1,220 and 1,400 pt, the [toolbar density switches](../../Sources/ArclightEditor/App/TopBar.swift#L17-L46). Avoid unrequested tab switching while someone is typing.

**A laptop handoff to test.** In the separate 1,100 × 700 fixture capture at three seconds with `counter` selected and an agent editing, floating chat covers most of the inspector. The [existing panel menu](../../Sources/ArclightEditor/AI/AIPanelControls.swift#L109-L139) offers floating, collapse and separate-window controls. Make the handoff explicit without requiring anyone to discover that menu.

1. At this width, default to a shared right rail. In Chat, show “Inspect counter · 3.00 s” alongside the relevant change. Activating it selects that layer, reveals its track and focuses the changed property in Inspector. If the layer was removed, show the last available revision with a return action.
2. Keep a visible “Back to chat” action with the agent’s state and any waiting permission. Incoming activity must leave the current numeric edit and keyboard focus alone. Returning restores the unsent draft, attachments, scroll position and insertion point.
3. Widen the window to dock both panes, then narrow again. Retain the last active pane and do not submit the draft, restart the chat, move the playhead or cover the property in focus. Honor an explicit floating preference and put Collapse on the panel header.

#### Measured palette contrast

The table uses the nine opaque sRGB values in [AppTheme](../../Sources/ArclightEditor/Shared/AppTheme.swift#L66-L137) and shared warning/danger colors from [Theme](../../Sources/ArclightEditor/Shared/Theme.swift#L29-L50), all against each theme’s **panel**. The numbers are ratios to one. Linearize RGB, weight by 0.2126, 0.7152 and 0.0722 and divide lighter luminance plus 0.05 by darker luminance plus 0.05. These are token comparisons. Actual backgrounds, opacity, antialiasing and focus rings need rendered checks.

| Theme | Text | Dim | Faint | Selected fill | Danger | Warning |
|---|---:|---:|---:|---:|---:|---:|
| Dark | 17.68 | 6.95 | 2.96 | 1.46 | 5.26 | 10.32 |
| Light | 18.97 | 5.50 | 2.42 | 1.26 | 3.61 | 1.84 |
| Vitesse Dark | 12.33 | 6.46 | 2.82 | 1.50 | 4.72 | 9.26 |
| Vitesse Light | 11.48 | 5.00 | 2.34 | 1.20 | 3.76 | 1.92 |
| Gruvbox Dark | 10.75 | 5.30 | 3.03 | 1.67 | 3.92 | 7.69 |
| Gruvbox Light | 10.22 | 4.29 | 2.45 | 1.36 | 3.32 | 1.69 |
| Nord | 10.84 | 5.41 | 2.72 | 1.45 | 3.32 | 6.51 |
| Tokyo Night | 10.59 | 5.16 | 2.76 | 1.52 | 4.54 | 8.91 |
| Catppuccin Mocha | 12.14 | 7.89 | 3.59 | 1.92 | 4.67 | 9.15 |

**Fix in shared controls.** Target 4.5 to 1 for readable normal text and 3 to 1 for essential control graphics or state indicators against adjacent colors. Reserve faint for decoration. Move [transport duration, frame and warning](../../Sources/ArclightEditor/Timeline/TransportBar.swift#L87-L106), inspector guidance and consequences of [editing an old message](../../Sources/ArclightEditor/AI/Chat/ChatRows.swift#L119-L130) to readable roles. Adapt error and warning foregrounds per theme. Pair selection tint with a leading mark, check or outline. The [primary layer row](../../Sources/ArclightEditor/Layers/NameRow.swift#L97-L109) already includes a mark.

**Keyboard and accessibility.** SwiftUI supplies some native semantics. Sparse custom markup does not establish actual VoiceOver behavior. Test the accessibility tree and the following tasks directly.

- [Keyframe controls](../../Sources/ArclightEditor/Inspector/KeyControls.swift#L14-L44) use 16 × 22 pt arrows and an 18 × 22 pt diamond without added spacing. [hitArea](../../Sources/ArclightEditor/Shared/HitArea.swift#L3-L18) defines a rectangle without growing it. Prototype 24 × 24 pt targets and move remove-animation away from frequent actions. Add a comfortable UI size for the 10.5–12.5 pt type system with row reflow.
- Require contextual name, state, action and visible focus in [IconButton](../../Sources/ArclightEditor/Shared/BaseControls.swift#L23-L44) and other shared controls. Announce “Add Rotation key at frame 114”, “Remove Rotation key”, selection count, lock owner, export phase and save failure. Avoid audible announcements on every playback tick.
- Expose a keyboard-navigable outline for [gesture-based layer rows](../../Sources/ArclightEditor/Layers/NameRow.swift#L110-L135) and an equivalent list for [drawn timeline keys](../../Sources/ArclightEditor/Timeline/Tracks.swift#L39-L60). Give the active lane frame, value, easing, next/previous and move/delete actions. Provide menu alternatives to drag, hover and wheel gestures. Reuse [EffortSlider’s adjustable action](../../Sources/ArclightEditor/AI/Chat/EffortSlider.swift#L83-L96) for other custom controls.
- Make the focus order predictable through toolbar, sidebar, canvas alternatives, timeline, inspector and optional chat. Restore focus after sheets and popovers. Keep hidden controls out of the focus chain. Test Full Keyboard Access, VoiceOver, Increase Contrast and Reduce Motion. Extend the [existing motion policy](../../Sources/ArclightEditor/App/Motion.swift#L4-L21) to direct scale and sliding transitions without suppressing user-authored playback.

**Pass.** At 1,100 × 700, 1,240/1,241, 1,399/1,400, 1,480 × 920 and a large display, exercise both sidebars, chat dock/float, a tall saved timeline, long names, Chinese text, audio lanes, warning banners and 24-scene results. No unreachable action or focus trap. Perform the core edit and export without a pointer, then with VoiceOver. Run token checks on every theme and rendered checks on dark, light and the weakest measured pairs.

### U12 · Give AI a clear scope and cost at the moment of action

[Workspace extras live under Appearance](../../Sources/ArclightEditor/App/Settings/EditorSettings.swift#L90-L103). [External agents](../../Sources/ArclightEditor/App/Settings/MCPSettings.swift#L13-L35) correctly explains that hiding activity does not stop external apps. [Approval cards](../../Sources/ArclightEditor/AI/Chat/ApprovalCard.swift#L20-L53) show a tool ID and up to six lines of detail, with affirmative choices styled as primary. [Automatic editor context](../../Sources/ArclightEditor/AI/Chat/Document+Chat.swift#L5-L29) includes selected layer information beyond manually pinned notes.

**Repair.** Label the appearance area “Workspace & Appearance”. Separate visibility, connection and permission controls. Keep a persistent indication of a connected external writer and a way to inspect it even with chat hidden. Show the active connection, destination, selected scope, script inclusion and outgoing files beside Send in a compact expandable summary. For approval, lead with the action in plain language. State which file or interval leaves the machine, destination provider, paid or unknown cost, and whether approval is for one operation. Provide fully expandable details with secrets redacted. Keep denial available by keyboard. Distinguish local preview from a provider request.

**Pass.** In chat-only, external-only, both and neither configurations, ask a tester who can edit, what will be sent, where to review a change and how to stop it. Exercise denial, disconnect, unknown cost, missing credentials, stale approval, long file names and wrong project focus using fixture providers. No real upload or billable request is required for this test.

## P2 · Tune expert speed after the core path works

### U13 · Test alternative arrangements with repeat users

Try a command search built on U1’s shared table, compact scene controls for single-scene projects, and a saved Review layout showing revisions beside the canvas. Compare them against the current searchable shortcuts, manual splitters and History. Retain a feature only if creators complete repeat tasks faster without more errors. Defer more editor themes, tour pages, elaborate panel docking, a broad graph editor and new workspaces until the core journey passes. There is no usage evidence here to justify removing existing advanced tools.

## Verification and research plan

**Engineering sequence.** Pair editor and storage owners on U2–U5. Land the small modifier and failed-Cut guards in parallel. Use the shared command table for keyboard alternatives, the shared export plan for delivery checks, and typed save/restore outcomes for all recovery UI. Then address onboarding, navigation and visibility. Reuse [Chrome tests](../../Tests/ArclightCoreTests/ChromeTests.swift#L145-L197), [timeline focus tests](../../Tests/ArclightCoreTests/TimelineTests.swift#L98-L131), [shared control rendering tests](../../Tests/ArclightCoreTests/BaseComponentsTests.swift#L33-L79), [recovery tests](../../Tests/ArclightCoreTests/PrivacyAndRecoveryTests.swift#L12-L94) and the [manual beta checklist](../beta-review.md). Extend offscreen tests with real window events, accessibility inspection and reopened-file assertions. The existing tests alone cannot settle those questions.

**Usability study.** Run a baseline round and a follow-up with fresh participants on the release candidate. Aim for ten per round across motion professionals, video creators new to motion tools and people who already work with agents. Include keyboard-first and VoiceOver users in the study and a dedicated accessibility pass. Use fresh local profiles, synthetic media and a simulated provider. Counterbalance equivalent tasks when comparing designs. Keep moderators silent until a task is blocked. Obtain consent for recording and collect task events without project content.

| Task prompt | What to record | Proposed go/no-go signal |
|---|---|---|
| “Open a sample, change something that moves and show me a playable file.” | Time to first visible change, skipped screens, help, successful playback | At least 8 of 10 unaided within five minutes. No involuntary setup. |
| “Make the lighthouse beam point higher at this moment and move its next key two frames.” | Wrong-object changes, filter resets, time to visible row, correct frame | At least 8 of 10 unaided. No hidden unrelated edits. |
| “Import this image, use it twice, then repair its missing reference.” | Discovery after import, duplicate assets, affected uses after repair | At least 8 of 10 unaided. All intended uses restored. |
| “Keep your change and recover the other version. Export the original sequence.” | Version survival, unplanned extra scene, unintended duration change | Both versions survive in every trial. No accidental delivery changes. |
| “Review the assistant’s change, keep your later edit and decline an upload.” | Predicted scope, recipient, charge, later edit and actual sends | No unintended upload or lost hand edit. Any failure blocks the affected action. |
| “Tell me what the joined movie contains, then deliver it without losing the previous file.” | Predicted duration, soundtrack, location and overwrite choice against actual file | Zero overwritten originals or false completions. At least 9 of 10 correct scope predictions. |

Use these small-sample thresholds to make release decisions. They cannot estimate population behavior. Report raw counts, median times, mistakes, assist level and accessibility blockers by cohort. Repeat failed tasks after fixes. A safety failure outweighs a fast median.
