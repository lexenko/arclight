# Architecture, document integrity and scale

[Release decision and prioritized backlog](README.md) · [Verification results](verification.md)

Arclight 0.1.10 beta · source snapshot `c94a5c2` · December 20, 2026

**Release assessment — hold v1.** A writer can successfully save the wrong edit to the wrong place. The most urgent examples are Redo after an agent edit, undo across theme scopes, and a deferred image result after navigation. The current disk lock protects each of those writes from concurrent interference. It cannot tell that the editor applied the wrong intent.

Keep the shared engine and portable project folder. First enforce which document, target and version each operation affects. That change makes Arclight’s strongest collaboration promise testable. A designer and an agent should be able to alternate edits, inspect what happened, and undo a specific change without guessing what else it will replace.

## Evidence and priorities

The [state probe](probes/StateProbe.swift) exercises twelve paths in disposable projects. A1–A12 below were observed locally. A6 uses a simulated provider result. A10 uses invented future fields. A11 exercises the real editor state writer and MCP handler without registering an application window. Source reviews below those findings are identified separately. No user artwork was used.

P0 means block stable release while the path is available. P1 means fix before release or explicitly narrow the supported behavior and fail safely. P2 means a follow-up improvement with a measurable trigger. These priorities reflect potential impact and reproducibility. They do not estimate prevalence in the user base.

| ID | Priority | Observed result | First safe change |
| --- | --- | --- | --- |
| [A1](#a1) | P0 | Opening an existing draft can replace it with a live blank scene | Keep opening read-only until an explicit create or recovery action |
| [A2](#a2) | P0 | Redo erases a subsequent agent edit | Invalidate redo on divergent changes |
| [A3](#a3) | P0 | Chat reports a successful restore while disk retains the edit | Restore with a fresh version check and return a result per target |
| [A4](#a4) | P1 | An external edit with the old revision is absent from history | Preserve both versions or enter recovery |
| [A5](#a5) | P0 | Undo of a detached thumbnail theme changes the project palette | Bind history entries to their original scope |
| [A6](#a6) | P0 | An image result for one scene modifies another | Check target and input before applying any deferred result |
| [A7](#a7) | P0 | A clean copy passes checks and loses required project audio | Use one dependency inventory and preflight the staged copy |
| [A8](#a8) | P0 | A missing scene silently drops from the index after a rename | Preserve unresolved entries until explicitly repaired |
| [A9](#a9) | P1 | A marker edit produces a history entry reading “no changes” | Compare all persisted fields |
| [A10](#a10) | P1 | A hypothetical newer file loses fields on save | Establish a version policy and reject unsafe writes |
| [A11](#a11) | P1 | MCP reports another workspace’s selected layer | Resolve a typed target without defaulting to the first scene |
| [A12](#a12) | P0 | MCP asset creation silently replaces an existing referenced file | Default to unique creation and require deliberate replacement |

## What to preserve

- **The dependency graph.** [Package.swift, lines 5–18](../../Package.swift#L5) defines an executable composing Editor, MCP and Core. Editor and MCP depend on Core independently. There are no third-party package dependencies in this manifest. The same model and renderer can serve both interactive and automated work. Preserve the absence of a UI-to-MCP source dependency.
- **A compact, editable representation.** [Node, lines 28–52](../../Sources/ArclightCore/Model/Scene.swift#L28) keeps arbitrary non-metadata properties. [Prop, lines 3–38](../../Sources/ArclightCore/Model/Prop.swift#L3) represents constants, keyframes and expressions explicitly. [SceneOps, lines 10–29](../../Sources/ArclightCore/Model/SceneOps.swift#L10) applies a batch to a value copy so a thrown operation need not leave half a scene edited. Keep the JSON interface for automation and version control.
- **Actual conflict checks.** [ProjectStore+Coordination, lines 4–36](../../Sources/ArclightCore/Model/ProjectStore+Coordination.swift#L4) locks the stable project directory and checks the decoded disk record against the cached value and expected revision. [Reload, lines 50–109](../../Sources/ArclightCore/Model/ProjectStore.swift#L50) publishes only after decoding all records and reuses unchanged records. [StorageCoordinationTests](../../Tests/ArclightCoreTests/StorageCoordinationTests.swift#L8) cover stale writes, malformed records, parallel stores and draft recovery. These protections are worth retaining through any refactor.
- **Save-before-leave behavior.** [Window close, lines 45–57](../../Sources/ArclightEditor/App/EditorWindowController.swift#L45), [app termination, lines 62–68](../../Sources/ArclightEditor/App/AppDelegate.swift#L62), and [save a separate draft, lines 59–87](../../Sources/ArclightEditor/Shared/Document+Persistence.swift#L59) give the user ways to retain work. Extend the same guarantee to every destructive action and deferred operation.
- **Reviewed, staged sharing.** [CleanProject, lines 114–147](../../Sources/ArclightCore/Model/CleanProject.swift#L114) checks the reviewed manifest again, stages files separately and avoids replacing the destination. Preserve that design while fixing dependency completeness. [Existing tests](../../Tests/ArclightCoreTests/PrivacyAndRecoveryTests.swift#L12) already cover private text, changed source, existing destinations and linked files.

## Reproduced failure paths

<a id="a1"></a>
### A1 · Opening a draft-only project writes a new scene over an existing ID

[Probe A1](probes/StateProbe.swift#L46) created a project with the actual [MCP scene_create handler](../../Sources/ArclightMCP/Tools+Scene.swift#L34), using `id=scene-1`, `draft=true`, `duration=17`. Constructing the editor document changed the project from one draft to zero drafts and one live five-second scene. Revision 1 was still present alongside revision 2. This is an unintended replacement with possible recovery through history.

[orderedScenes](../../Sources/ArclightCore/Model/ProjectStore.swift#L122) excludes drafts. [EditorDocument.init, lines 116–139](../../Sources/ArclightEditor/Shared/EditorDocument.swift#L116) treats an empty live list as permission to save a fixed starter ID, before even initializing the renderer. The regular [sidebar blocks deleting the last live row](../../Sources/ArclightEditor/App/ScenesSidebar.swift#L139). The exposed path is opening an externally prepared project, including CLI-created folders populated by an agent.

**Fix and gate.** Move starter creation to explicit new-project creation. Existing empty or draft-only projects can use the [placeholder already present](../../Sources/ArclightEditor/App/Document+Thumbnails.swift#L30), with actions to create a live scene or inspect drafts. Reject an existing ID on create. Test draft-only projects with colliding and noncolliding names, empty thumbnail workspaces, read-only folders and renderer initialization failure. Opening and closing must leave authored records, index and revision counts unchanged.

<a id="a2"></a>
### A2 · Redo can overwrite a valid newer agent edit

[Probe A2](probes/StateProbe.swift#L56) changed duration from 3 to 8, saved, called the menu’s Undo path and saved again. Another writer used MCP `scene_apply` with the latest revision to set the scene name to “Agent”. After a poll the editor showed “Agent” and still allowed Redo. Redo saved duration 8 with no name. **The newer, independent rename was removed.**

[Local edits](../../Sources/ArclightEditor/Shared/EditorDocument.swift#L152) cap undo at 200 and clear redo. [Remote adoption, lines 138–173](../../Sources/ArclightEditor/Shared/Document+Persistence.swift#L138) appends the old snapshot without clearing redo or applying the cap. [Redo, lines 185–188](../../Sources/ArclightEditor/Shared/EditorDocument.swift#L185) swaps the full scene. Since polling already advanced the base revision, the disk check legitimately accepts the write.

**Fix and gate.** Route scene and artboard adoption through one bounded history operation. On a new external branch clear redo, retain the intentional ability to undo the external edit, and reconcile selection, solo state and playhead. A future three-way merge could preserve disjoint changes, but invalidating redo is the predictable first release behavior. Extend [liveReloadPicksUpExternalWrites](../../Tests/ArclightCoreTests/EditorTests.swift#L55) with redo, same-field and disjoint edits, 500 remote updates, a simultaneous drag, and a page edit affecting only another board.

<a id="a3"></a>
### A3 · Chat rewind can report success without restoring the project

[Probe A3](probes/StateProbe.swift#L71) captured a checkpoint, used MCP to rename the active scene, then immediately invoked revert before the editor’s next scheduled poll. The method reported scene `a` restored. A subsequent poll left the editor unnamed while an independent reload still read “Agent”.

[revertChat, lines 46–70](../../Sources/ArclightEditor/AI/Chat/Document+Chat.swift#L46) reloads the store without synchronizing the working copy. [restore, lines 201–208](../../Sources/ArclightEditor/Shared/Document+Persistence.swift#L201) edits the stale working copy, which can already equal the checkpoint. Saving then reports unchanged. The caller counts the scene as restored and stamps the new files as seen, preventing the normal poll from correcting the discrepancy. The same caller ignores a failed restore’s outcome.

There are additional scope limits in the source. Checkpoints contain scene revisions. Newly created scenes, deleted scenes, project settings, thumbnails and files cannot be fully reversed with that map. Missing snapshots and failed saves can be skipped. [ChatController+History, lines 5–41](../../Sources/ArclightEditor/AI/Chat/ChatController+History.swift#L5) can report that nothing changed or truncate subsequent messages despite an incomplete rewind. The [confirmation copy](../../Sources/ArclightEditor/AI/Chat/ChatRows.swift#L186) describes restoring scenes, so scope the first fix to existing scenes and clearly list exclusions.

**Fix and gate.** Compute a before/after plan from a fresh coordinated read. Distinguish restored, already equal, missing, expired, divergent and write-failed targets. Compare against the last revision produced by the turn, flag subsequent human edits, and request explicit choice before replacing those edits. Commit against the exact inspected version, re-read and reconcile the editor, then mark the result. Preserve the conversation on any unexpected partial result. Test immediately after a turn, after polling, after a subsequent human edit, failed save, missing snapshot, interrupted batch, and stale checkpoint. Every reported success must match a separately reopened project.

<a id="a4"></a>
### A4 · Same-revision external edits can disappear from recoverable history

[Probe A4](probes/StateProbe.swift#L81) wrote valid JSON directly while leaving revision 1 unchanged. Poll displayed “External”. After a local edit to “Next”, the only disk snapshots were the original unnamed version and “Next”. [Save, lines 138–146](../../Sources/ArclightCore/Model/ProjectStore.swift#L138) records the previous content only if a snapshot for that revision is absent. The existing [same-revision test](../../Tests/ArclightCoreTests/StorageCoordinationTests.swift#L39) demonstrates stale-write refusal before reload. The probe covers the next edit after reload.

**Fix and gate.** If disk and history share an ID and revision but differ semantically, preserve the distinct content under a new recovery identity or require explicit reconciliation before the next write. Never replace a prior snapshot under the same identity. Include direct edits, revision rollback from source control, delete/recreate and expired history in tests. Preserve all three states after reopening, or block with a recoverable explanation. Document the actual retention policy.

<a id="a5"></a>
### A5 · Theme Undo writes to the currently visible workspace

[Probe A5](probes/StateProbe.swift#L94) started with a white project accent and a detached red page accent. It changed the page accent to green, switched to Motion and issued Undo. The project became red and the page stayed green. This can change the appearance of every linked scene in one action.

[ThemeHistory, lines 4–29 and 43–84](../../Sources/ArclightEditor/Inspector/Document+Theme.swift#L4) stores dictionaries and infers undo order from scene equality. It does not store the identity of the theme owner. [Switching targets](../../Sources/ArclightEditor/App/Document+Scenes.swift#L17) clears the scene stacks while leaving theme history intact. [writeDetachedTheme, lines 248–252](../../Sources/ArclightEditor/App/Document+Thumbnails.swift#L248) also returns true when the underlying page application fails.

**Fix and gate.** Record the exact scope, original link mode, before and after values and sequence number. Use the stored scope when undoing, or make out-of-scope undo unavailable. Coalesce only within the same scope and key. Move the history cursor and show success only after a confirmed write. Test two detached pages plus the project, link/unlink, switching in both directions, external palette changes and failed writes. Compare all three palettes on disk after each operation. Extend [the existing detached-theme test](../../Tests/ArclightCoreTests/ThumbnailEditorTests.swift#L104).

<a id="a6"></a>
### A6 · Delayed image work is applied to the current scene

[Probe A6](probes/StateProbe.swift#L112) supplied a simulated provider completion shaped like [removeBackground](../../Sources/ArclightCore/Generate/ImageAI.swift#L27). Both scenes had a layer called `photo`. Starting on A and opening B before completion left A pointing to `a.png` and wrote `a-cutout.png` onto B. The probe exercises the actual asynchronous dispatch, edit and save code. It does not measure a remote provider.

[runImageAI, lines 18–42](../../Sources/ArclightEditor/Canvas/Document+ImageAI.swift#L18) captures the initial scene for computation, then applies the result to the active document without an identity or input check. [frameFromVideo and addReference](../../Sources/ArclightEditor/App/Document+Thumbnails.swift#L309) deserve the same review. The former places a frame on the current target. The latter constructs a new reference list from the original page after an asynchronous operation. Those two cases were inspected only.

**Fix and gate.** Bind each job to project identity, typed target, input version, selected layer and source fingerprint. On divergence keep the result in Assets and offer “Review on original layer”. Avoid silently switching workspaces. Return a typed result from applying operations so failure cannot be followed by a success message. Track task lifetime through close and cancellation. Test delayed completions with same IDs across targets, changed source on the same layer, deletion, window close, two jobs completing out of order and cancellation after file creation.

<a id="a7"></a>
### A7 · Clean Project omits a soundtrack required for joined export

[Probe A7](probes/StateProbe.swift#L137) wrote a valid PCM WAV referenced exclusively by `Project.soundtrack`. The source mix succeeded. The exported manifest contained only `project.json` and `scenes/a.json`. Doctor returned “no problems” on the copy. [ProjectSound.checkedMix](../../Sources/ArclightCore/Audio/ProjectSound.swift#L99) then threw “Unreadable soundtrack source” for `music.wav`. This demonstrates a broken handoff before video encoding.

[MediaInventory.add(project), lines 33–36](../../Sources/ArclightCore/Model/MediaInventory.swift#L33) collects theme and language images but omits soundtrack references. [CleanProject, lines 38–42 and 92–102](../../Sources/ArclightCore/Model/CleanProject.swift#L38) relies on that inventory. [Doctor](../../Sources/ArclightCore/Model/Doctor.swift#L19) scans live scenes and scene-level audio. The [Assets filter](../../Sources/ArclightEditor/Library/AssetsPanel.swift#L75) also uses this inventory and can classify the track as unused. That filter does not remove files.

**Fix and gate.** Add soundtrack references immediately, including muted clips for editable handoff. Introduce a typed dependency walker shared by the editor, CLI, MCP, sharing and export. Track why each asset is included, where it is used and whether absence is fatal. Enumerate artboards, language overrides, image/depth pairs, model files, per-scene and project audio, nested assets and linked symbols. Explicitly classify optional references, fonts, drafts and private metadata. Check the staged copy before publishing. Test actual mix generation after copying, missing files, muted clips, alternate languages and unrelated assets whose filenames happen to match text or theme values. Keep the original private-file exclusion tests.

<a id="a8"></a>
### A8 · An incomplete folder can become a valid-looking shorter project

[Probe A8](probes/StateProbe.swift#L160) simulated an externally missing file in a two-scene project. Reload showed only A, Doctor reported no problems and renaming the project persisted an index containing only A. The probe removed the file deliberately. **The defect is silent loss of the reference and order during an unrelated write.**

[Reload, lines 64–109](../../Sources/ArclightCore/Model/ProjectStore.swift#L64) silently intersects indexed IDs with observed records and appends unindexed records in sorted order. Duplicate IDs collapse by dictionary assignment. [Project update](../../Sources/ArclightCore/Model/ProjectStore.swift#L283) compares against the original disk index, then writes the filtered project. [CleanProject](../../Sources/ArclightCore/Model/CleanProject.swift#L52) already handles ID mismatch and missing references more strictly.

**Fix and gate.** Keep the raw index and separate diagnostics for missing, orphaned, duplicate, conflicting and mismatched IDs. Leave missing rows in place with “Locate”, “Restore from history” or explicit removal. Prevent ambiguous export or index rewrite until repaired. Automatically discoverable orphaned scenes can remain useful through a non-destructive import action. Test a temporarily unavailable volume, interrupted multi-file write, duplicate index rows, a mismatched filename and concurrent creation. Recovery must preserve exact order.

<a id="a9"></a>
### A9 · The change summary omits real edits

[Probe A9](probes/StateProbe.swift#L171) added one marker and saved a new revision summarized as “no changes”. [SceneDiff, lines 107–121](../../Sources/ArclightCore/Model/ActivityLog.swift#L107) compares nodes and some settings. Relative to [Scene, lines 55–72](../../Sources/ArclightCore/Model/Scene.swift#L55) it omits markers, reference audio, sounds, loudness, draft status and theme. These additional omissions were established by inspection. [The editor](../../Sources/ArclightEditor/Shared/Document+Persistence.swift#L28) reuses that summary for both history and activity.

**Fix and gate.** Compare persisted content excluding revision identity. Record categories such as audio, markers, ordering, theme and timing. Make empty summaries conditional on equal content after normalizing revision. Add a table-driven one-field mutation test and a combined reorder-plus-property edit. Older summaries can remain readable without rewriting the user’s history.

<a id="a10"></a>
### A10 · The format has revision numbers but no forward-write protection

[Probe A10](probes/StateProbe.swift#L177) added synthetic `formatVersion=999` and `futureMetadata` to a project index. Ordinary reload and rename succeeded and removed both fields. This models compatibility risk. It is not evidence of a published newer Arclight format. [Project CodingKeys and encoding](../../Sources/ArclightCore/Model/Scene.swift#L189), [scene decoding](../../Sources/ArclightCore/Model/Scene.swift#L78) and [thumbnail decoding](../../Sources/ArclightCore/Model/Thumbnail.swift#L95) enumerate known fields. A save counter cannot express format compatibility.

**Fix and gate.** Treat no version as the legacy beta format. Define a manifest version independent of record revisions, explicit defaults, supported reader and writer ranges and a copy-first migration. Open newer unsupported documents read-only across editor, CLI and MCP. Preserve approved additive fields or refuse writable access when unknown semantics matter. Migrate only on explicit save or upgrade. Test all bundled examples plus real anonymized 0.1.x fixtures, migration twice, unsupported versions and interruption between records. Compare render, audio, editable structure and original bytes. Older binaries cannot retroactively enforce this, so retain the beta-compatible original during migration.

<a id="a11"></a>
### A11 · MCP can report a selection from the wrong workspace

[Probe A11](probes/StateProbe.swift#L198) set the document to thumbnail `p`, artboard `board`, selected layer `title` and let the editor write its state. The layer text was “Thumbnail title”. The real `editor_state` handler returned scene “?” and selected text “Motion title” from the first scene. As expected, the standalone document lacked a registered window, so MCP marked this as last-session state. The layer lookup is the same regardless of the presence label.

[The state writer](../../Sources/ArclightEditor/Shared/Document+Persistence.swift#L217) includes workspace, thumbnail and artboard and writes a null scene in thumbnail mode. [The reader](../../Sources/ArclightMCP/Tools+Editor.swift#L27) only resolves the scene. [ProjectStore.scene(nil)](../../Sources/ArclightCore/Model/ProjectStore.swift#L126) selects the first live scene. This probe demonstrates misinformation to the agent, not a subsequent edit.

**Fix and gate.** Share a versioned `EditorState` value and target resolver in Core. Carry the workspace, target, selection set, revision and timestamp. Distinguish no selection, deleted target, stale state and missing state. Never infer a selected layer from a default scene. Test same IDs across motion and two artboards, target deleted in another process, no selected layer, reopened windows and legacy state files.

<a id="a12"></a>
### A12 · Creating an image with the same name silently changes the artwork

[Probe A12](probes/StateProbe.swift#L222) created a scene referencing `icon.png`, then called MCP `asset_write` twice, first for a red SVG rectangle, then a blue rectangle with the same output name. The original PNG bytes changed. Scene history still contained only revision 1. Restoring that scene cannot recover the prior bytes because the snapshot stores the same asset path.

[asset_write, lines 139–190](../../Sources/ArclightMCP/Tools+Library.swift#L139) describes creation and has no replacement argument. [AssetWriter, lines 66–74](../../Sources/ArclightCore/Library/AssetWriter.swift#L66) uses atomic replacement at the chosen path. Atomicity protects against partial bytes but permits overwriting a different image. By contrast, [ProjectStore.installAsset, lines 229–258](../../Sources/ArclightCore/Model/ProjectStore.swift#L229) already supports collision-safe creation and explicit replacement.

**Fix and gate.** Route generated bytes through the same exclusive-create mechanism and return the actual chosen filename. Make deliberate replacement separate, list all dependent scenes and pages, guard against intervening file changes and retain a recoverable prior asset. Test duplicate request names, normalized names that collide after SVG conversion, simultaneous requests, cancellation, intentional replacement and reverting an older scene after replacement. Original images must survive every implicit create.

## Scaling evidence

[StoreProbe.swift](probes/StoreProbe.swift) ran against the local 0.1.10 release object on Apple M5 Pro, macOS 27.3, Swift 6.4.2. Forty timed operations per row, median of middle two samples and nearest-rank p95, one run on local temporary storage. The scene fixtures use five static properties per shape, changing only the first layer’s x coordinate. Reload timings use cached empty scenes. History timings use one small scene. These are isolated store timings in milliseconds, excluding view updates, render, agent analysis and concurrent writers. They establish a baseline on one fast machine, not a supported hardware minimum.

| Operation | Workload | Median ms | p95 ms |
| --- | --- | ---: | ---: |
| Save | 10 shapes | 0.73 | 0.98 |
| Save | 250 shapes | 2.70 | 2.89 |
| Save | 1,000 shapes | 8.33 | 8.53 |
| Warm reload | 1 scene | 0.11 | 0.12 |
| Warm reload | 25 scenes | 0.85 | 0.92 |
| Warm reload | 250 scenes | 7.72 | 7.95 |
| Read history | 200 saves, 200 retained | 3.84 | 3.94 |
| Read history | 1,000 saves, 200 retained | 18.18 | 18.76 |

**History is the first optimization to make.** Reading the same number of retained snapshots took 4.8 times as long at p95 after five times as many saves. [ProjectStore, lines 174–213](../../Sources/ArclightCore/Model/ProjectStore.swift#L174) prunes snapshots to 200 but decodes the full log and checks each referenced file. [HistoryPanel, lines 73–81](../../Sources/ArclightEditor/Activity/HistoryPanel.swift#L73) does this synchronously as revisions change. A single measured history read can exceed a 60 Hz frame interval. That is a risk of visible delay, not a measured dropped frame. The [history tool](../../Sources/ArclightMCP/Tools+Editor.swift#L108) can do this per scene before applying a global limit.

Compact a bounded index under the same writer lock, preserve a monotonic high-water revision even when snapshots expire, and rebuild the index from snapshots after a crash. If an audit trail is needed, keep it separate from the UI list. Load asynchronously and discard responses for superseded targets. Explain “Last 200 saved versions” in [history help](../../Sources/ArclightEditor/Activity/HistoryPanel.swift#L45) and [the project guide](https://github.com/xndrpr/arclight/blob/c94a5c2953a1e6500cec4b87d2b4f7d2bd41656f/README.md#L345). Proposed regression gate on identical hardware for 10,000 saves versus 200 saves with 200 retained: at most twice the baseline p95 and at most 200 record reads plus bounded index overhead.

**Save and reload cost depend on unrelated work.** [Editor persistence](../../Sources/ArclightEditor/Shared/Document+Persistence.swift#L6) schedules a main-queue save after 400 ms. [Gesture end](../../Sources/ArclightEditor/Shared/EditorDocument.swift#L177) can force one immediately. Save compares and encodes a whole scene, writes both working record and snapshot, computes a diff and enumerates history. The [document timer](../../Sources/ArclightEditor/Shared/EditorDocument.swift#L144) wakes every 500 ms. [Polling](../../Sources/ArclightEditor/Shared/Document+Persistence.swift#L107) short-circuits unchanged directory stamps, with a deeper scan at five seconds. MCP calls such as scene edits may independently request [a reload for logging before dispatch and another in requireStore](../../Sources/ArclightMCP/Server.swift#L137), followed by [a post-call reload](../../Sources/ArclightMCP/Server+Activity.swift#L105). Those statements describe call sites. The benchmark did not time an end-to-end MCP request.

Prioritize a request-scoped consistent read, a commit receipt for logging, incremental invalidation and a fallback reconciliation scan. Move blocking file work off the UI queue only after the editor can distinguish a save acknowledgment for the previous draft from a save of the current draft. Do not weaken the final disk comparison to buy speed.

**Measure the actual interaction next.** Keep [the 1,050-layer operation checks](../../Tests/ArclightCoreTests/LayerPerformanceTests.swift#L7) and [the 24-scene replay](../../Tests/ArclightCoreTests/SceneReplayBenchmarkTests.swift#L49). Their timing output does not enforce a latency ceiling. Add signposts at input, first updated frame, save start/finish, lock wait, external commit, adoption and history publish. On a minimum-supported Mac and a contemporary one, record p50, p95, worst stall and peak memory for warm and cold storage. Run a ten-minute mixed sequence with 250 layers, 25 scenes, two windows, audio and incoming edits while the history panel is open. Proposed initial goals are p95 edit-to-visible feedback under 50 ms, no main-thread file operation above 16 ms in that workload and p95 adoption within one second of an atomic external edit when no local draft or gesture blocks adoption. Fail on any lost update. Characterize slower network or sync folders separately before promising them.

## Architecture and maintainability review

The snapshot contains 421 production Swift files and 62,022 lines, plus 104 test Swift files and 19,090 lines. Counts include comments and whitespace, exclude fixtures, and come from paths under Sources and Tests. Core has 24,311 lines, Editor 31,713, MCP 5,706 and the CLI entry point 292. The largest production file has 511 lines. **The difficult part is following responsibility across files.** Twenty-one files in ten directories declare an extension on EditorDocument, in addition to [the document itself](../../Sources/ArclightEditor/Shared/EditorDocument.swift#L6). Boundary quality matters more here than imposing a smaller file limit.

### Where changes cascade

| Current source pattern | Why it matters | Preferred boundary |
| --- | --- | --- |
| The document holds the working scene, a synchronized copy, base revision, effective project, workspace, target, undo arrays, selection, clock, chat, renderer and file timers | Several independently mutable values represent one editing session. A2, A3, A5 and A6 arise from updating only part of it. | A main-actor document facade with a focused editing session, an independent playback clock, window state and a queue of jobs. Replace a target and its baseline together. |
| [Artboard.asScene](../../Sources/ArclightCore/Model/Thumbnail.swift#L39) reuses motion rendering. [Target switching](../../Sources/ArclightEditor/App/Document+Scenes.swift#L17) infers identity from a tilde. [History](../../Sources/ArclightCore/Model/ProjectStore+Thumbnails.swift#L4) uses a prefixed key. | Reuse is valuable. String conventions can diverge because [SafeName.component](../../Sources/ArclightCore/Support/SafeName.swift#L29) accepts more characters than the MCP creation ID grammar. | Keep artboards as renderable scene projections. Use a shared enum for persisted intent, history and selection. Centralize legacy ID parsing and reject ambiguous encodings on write. |
| [SceneOps](../../Sources/ArclightCore/Model/SceneOps.swift#L143) accepts JSON dictionaries. [MCP validates before saving](../../Sources/ArclightMCP/Tools+Shared.swift#L5). [Editor edits](../../Sources/ArclightEditor/Shared/EditorDocument.swift#L152) may operate directly on values. | Rendering diagnostics and structural storage invariants have different costs. The same action can receive different checks depending on entry point. | Decode wire JSON at the boundary. Use typed commands for high-risk mutations, common structural checks on commit, and separate expensive visual checks. Let users save recoverable in-progress work with warnings for missing media. |
| [Template insertion](../../Sources/ArclightEditor/Library/Document+Library.swift#L5) can update tokens before instantiation and swallow an index-write error. [MCP templates](../../Sources/ArclightMCP/Tools+Library.swift#L71) validate earlier. | UI and agent paths have different error behavior. A failed insertion can leave token changes behind. | Share a prepared template plan containing token additions and scene changes. Validate both first and report actual committed actions on failure. |
| [Core](../../Package.swift#L12) contains schema, persistence, Metal, provider backends, credentials and network transports. Chat alone is 6,192 lines. [Editor initialization](../../Sources/ArclightEditor/Shared/EditorDocument.swift#L131) and [MCP validation](../../Sources/ArclightMCP/Tools+Shared.swift#L6) require a renderer. | A nonvisual undo or revision test can need a GPU. [EditorDocumentTests](../../Tests/ArclightCoreTests/EditorTests.swift#L7) is Metal-gated. | Extract a pure document session and inject expression evaluation. Later separate provider adapters and rendering behind narrow interfaces if build times or ownership justify separate Swift targets. |
| Swift tools version 6, Swift language mode 5. Source contains 23 detached task sites and 21 unchecked Sendable declarations. | Counts are review prompts only. [Fill](../../Sources/ArclightEditor/Canvas/Document+ImageAI.swift#L96) passes the document renderer to [a detached render](../../Sources/ArclightCore/Generate/ImageAI.swift#L102), while [Renderer](../../Sources/ArclightCore/Render/Renderer.swift#L25) has mutable caches and flags. | Give render resources a single owner. Capture a bitmap on the owner or use a distinct worker renderer. Enable strict concurrency diagnostics incrementally and require a documented isolation or locking argument for each unchecked type. |

### Additional source risks to validate

These are inspection findings and proposed tests, separate from the twelve observed paths.

1. **P1 · Multiple files are individually atomic.** [changeIndex and installRecord](../../Sources/ArclightCore/Model/ProjectStore+Coordination.swift#L46) can roll back some thrown failures, but an interrupted process cannot run a catch block. Introduce deterministic fault points before and after the index, snapshot, record and history append. Restart after each fault. Require the old state, complete new state or explicit repair mode. Add a small recoverable transaction marker for operations spanning files if fault tests expose ambiguity. Keep partial batch behavior explicit. [Batch strict mode](../../Sources/ArclightMCP/Tools+Scene.swift#L158) prevents writes after failed prevalidation, while commit-time failures can leave earlier successes intact, as [documented](../next-release.md#L29).
2. **P1 · Activity and annotations have weaker concurrency guarantees.** [JSONL append](../../Sources/ArclightCore/Support/JSONFormat.swift#L39) seeks to end and writes. [ActivityLog trimming](../../Sources/ArclightCore/Model/ActivityLog.swift#L46) can replace the file independently. [Pinned notes](../../Sources/ArclightCore/Model/Notes.swift#L35) use read-modify-write with a missing-or-invalid fallback. [Project decisions](../../Sources/ArclightMCP/Tools+Script.swift#L17) read and write separately. Stress two MCP processes and the editor with concurrent append, resolution and trimming. Preserve independent writes, detect malformed data and never claim an audit event that was not stored. Use a dedicated serialization mechanism or include events inside the owning transaction. Avoid reacquiring the same directory lock recursively.
3. **P1 · Validation must reflect the actual target.** [Doctor](../../Sources/ArclightCore/Model/Doctor.swift#L19) uses project-level theme tokens for the live-scene loop. [The editor](../../Sources/ArclightEditor/Shared/EditorDocument.swift#L205) merges scene tokens and chooses a language variant. [CLI validate](../../Sources/Arclight/main.swift#L181) iterates live scenes, even though the usage says every scene. Document which checks apply to deliverables, drafts and artboards. Test valid scene-only tokens, active language images, missing project tracks, detached themes, malformed dimensions and unsupported IDs. Surface path, target, severity and repair action consistently.
4. **P1 · Separate window state from authored content.** [Switching workspaces](../../Sources/ArclightEditor/App/Document+Thumbnails.swift#L72) rewrites project settings. [FileStamp.hold](../../Sources/ArclightCore/Render/FileStamp.swift#L4) is a process-wide switch assigned by [each document’s playing flag](../../Sources/ArclightEditor/Shared/EditorDocument.swift#L38). Test opening one folder through aliases, overlapping windows and one project stopping as another plays. Preserve per-project reopening preferences in local state if they are not a deliberate shared setting. Make playback cache policy renderer-local.
5. **P2 · Optimize animation only after profiling.** [Evaluator.value](../../Sources/ArclightCore/Animation/Evaluator.swift#L81) linearly locates the right keyframe and [evaluate](../../Sources/ArclightCore/Animation/Evaluator.swift#L136) rebuilds an ID lookup per sample while memoizing within a frame. [SceneOps.setProp](../../Sources/ArclightCore/Model/SceneOps.swift#L31) scans and sorts on insertion. Benchmark dense keyframe tracks, repeated scrubs and deeply nested groups. Use binary search for long sorted tracks or a versioned layer index only if those operations dominate. Verify coincident keys, backward scrubbing and invalidation after unsaved edits.

### Practical refactor sequence

1. **Protect content first.** Convert the probes into failing regression cases in the owning test suites, then fix one invariant per change. Start with creation versus replacement, preserve unresolved index entries and make dependency checks complete. These changes do not require restructuring the package.
2. **Create a shared editing contract.** Move the typed edit target and versioned editor state to Core. Carry a project identity, target, baseline revision and a working-copy generation through editing, jobs, undo and restoration. Commit results must distinguish success, unchanged, conflict, missing input, failure and partial completion. Return the new record, actual revision and changed fields so UI, history and activity can use the same facts.
3. **Consolidate history and recovery.** Keep full value snapshots initially because they make rollback understandable. Use one bounded command history with scope and sequence, coalescing only continuous gestures on one target. Keep on-disk recovery independent from in-memory Undo, retain recovery copies for replacements and add restore previews for agent turns. Measure memory before replacing snapshots with deltas.
4. **Isolate work and make it observable.** Use a serialized project writer off the UI thread while retaining cross-process coordination. Persist immutable snapshots. A late acknowledgment can advance the saved baseline but cannot clear a newer dirty generation. Explicit save, close and export must flush the requested generation or show recovery. Bind all render jobs to immutable plans and owners. Add cancellation and owner-lifetime tests before moving further work off the main thread.
5. **Freeze the project contract.** Publish the supported schema versions, compatibility rules, asset ownership, recovery behavior, actual history retention and migration examples. Keep the current Swift package structure until these boundaries have tests. Then consider smaller targets for independent builds. A full rewrite would increase migration risk during the period when the team most needs trustworthy fixtures.

## Running the probes

Use a disposable copy of the reviewed checkout including this audit directory, a Metal-capable Mac and full Xcode. The probes were run by linking against the locally built beta objects using the Swift 6.4.2 build layout. They are diagnostic programs with printed observations, outside the package targets. They do not change application code or open a user project. The first program needs testable debug modules. The second needs an optimized release module. From the repository root in the copy, run the following in zsh.

```sh
swift build -c debug -Xswiftc -enable-testing
swift build -c release
work="$(mktemp -d)"
mkdir -p "$work/home" "$work/presence"
export CFFIXED_USER_HOME="$work/home" ARCLIGHT_PRESENCE_DIR="$work/presence"
swiftc -I .build/debug .build/debug/Arclight{Editor,Core,MCP}.o \
  docs/audit-v1/probes/StateProbe.swift -o "$work/state"
"$work/state"
swiftc -O -I .build/release .build/release/ArclightCore.o \
  docs/audit-v1/probes/StoreProbe.swift -o "$work/store"
"$work/store"
```

Some SwiftPM build systems place modules under `Modules/` and individual object files under per-target `*.build/` directories. In that layout use `-I .build/debug/Modules` and `.build/debug/Arclight{Editor,Core,MCP}.build/*.swift.o` for the first program, with the equivalent release paths for Core alone in the second. Each example creates and removes its own temporary project. An unexpected “Probe threw” indicates incomplete execution. A successful process exit alone does not mean the release passed. Compare observations with the gates above, then carry those gates into Swift Testing with explicit assertions.

These probes do not assess crash frequency, VoiceOver, GPU frame rate, real provider reliability, operating-system power loss, networked volumes or behavior on older hardware. The [feature](features.md) and [editor experience](ux.md) appendices cover related delivery, product and interaction decisions.
