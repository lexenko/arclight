# Arclight 0.1.10 beta → stable v1

**Release decision on 20 December 2026 — hold v1. Ship a focused beta repair first.** The best part of Arclight is the ability to open an ordinary editable project, change it by hand or with an agent, check it and render it locally. The serious failures happen between those steps. A valid save can go to the wrong scene. An export can destroy the last approved file and then fail. A clean project can lose its music and still pass its check.

**Proposed v1 promise**

Make a short motion graphic on a Mac, revise it without losing approved work, and deliver a verified movie, transparent overlay or still with an editable source copy. No account required for the manual workflow. AI is optional. Start with creators making recurring branded titles, data explainers and product graphics for a longer edit. Keep the existing 2D and 3D tools in that workflow.

The assessment covers `main` at `c94a5c2`. App and test code match `v0.1.10-beta`. It is a proposed plan, separate from the [public roadmap](../../ROADMAP.md). The audit adds documents and standalone probes only.

## Why the green suite is insufficient

A fresh release build passed **786 tests in 122 suites**, strict lint, generated documentation checks, validation of all 11 examples, 44 smoke renders and a 12-request MCP session. The examples are all silent, single-scene, 30 fps projects. The tested MCP export produces a still. Neither exercise tells us what happens to an approved movie when audio assembly fails at the end of a second export.

| Reproduced result | Consequence |
|---|---|
| [D1–D2](verification.md#failure-ledger-from-executable-tests) A 30-frame movie was replaced by a silent 32-frame file despite a failed job. Two dotted scene names shared a PNG folder, losing the first sequence and an unrelated file. | Users can lose work outside project history. Stop destructive writes first. |
| [A12](architecture.md#a12) A second agent-created icon with the same name changed the first image's bytes. The referencing scene stayed at revision 1. | Scene history cannot restore the original artwork. Protect the media as well as the JSON. |
| [A2](architecture.md#a2), [A3](architecture.md#a3), [A5](architecture.md#a5), [A6](architecture.md#a6) Redo erased an agent rename, chat reported a restore that never reached disk, palette Undo crossed workspaces and a delayed image result wrote into another scene. | Locking alone cannot decide which target the person intended to change. |
| [A7–A8](architecture.md#a7), [D3–D5](verification.md#failure-ledger-from-executable-tests) A shared project omitted its sole music bed. Missing narration produced a successful silent file. A missing scene passed checks and shortened the master. The CLI included project audio on a separate scene where MCP excluded it. | “Complete” needs to mean the expected content survived, including dependencies. |
| [D7](verification.md#failure-ledger-from-executable-tests) Strict critique passed a translated title that overflowed by 424 pixels. The direct-text version produced a byte-identical PNG and a clipping error. | Quality checks have to evaluate the version that actually ships. |

The delivery cases reproduced on a clean build and the local packaged beta. The delayed image test simulated a result, and the compatibility probe used a hypothetical newer file. Keyboard, accessibility and other source findings are labeled separately. These are failure examples, with no estimate of how often customers encounter them.

**Until the repair lands**, work on a duplicate project, export into a new empty directory per delivery, avoid dotted IDs for PNG sequences in the same batch, use unique asset names, and reopen clean copies with the original media unavailable. Keep previous masters and check sound and sequence length manually. Avoid interleaving human and agent edits when relying on Undo or chat rewind. These are temporary mitigations for beta users.

## Where Arclight can compete

[Powermove 2.1.2](https://github.com/iterative-computer/powermove/releases/tag/v2.1.2) is the latest release observed for this audit. Its [product](https://trypowermove.com/), [MCP and undo workflow](https://github.com/iterative-computer/powermove/releases/tag/v2.0.9) and [headless CLI documentation on main](https://github.com/iterative-computer/powermove/blob/main/docs/native/cli.md) make “native, open source, AI, MCP and a timeline” weak differentiators. Powermove has a convincing story for footage editing and custom extensions. Its [2.1.0 audio and caption features](https://github.com/iterative-computer/powermove/releases/tag/v2.1.0) and [2.1.1 editorial controls](https://github.com/iterative-computer/powermove/releases/tag/v2.1.1) make copying that scope costly.

**Make the second delivery the demo.** A creator changes 45% to 52%, brings in a longer German headline and asks the agent to accelerate only the entrance. Arclight shows exactly which keys changed, catches overflow, lets the creator repair it, and exports both languages to distinct files. A colleague can open the clean project, change the brand color and rerender with the right audio. That combines several existing investments into one reason to return.

| Invest in | Minimum for v1 | Evidence to collect next |
|---|---|---|
| Checks tied to artwork | The chosen language, fonts, images, timing and mix are checked. Click a finding to see the affected object and frame. Keep aesthetic advice dismissible. | Seed real defects and intentional exceptions. Track misses, false alarms, time to repair and successful recheck. |
| Safe collaboration | Show the target, observed revision and real changes. Let a user recover an earlier version without silently reverting later work. | Alternate manual and agent edits, switch scenes mid-job and reopen the result. Count collateral changes, stale writes and incorrect success messages. |
| Repeatable variations | Name each output by variant. Support two languages at one size, a reusable palette and a verified clean copy. Manual repeat is sufficient initially. | Compare second-delivery time and corrections with a matched Powermove task. Add batch presets only when repeat work warrants them. |
| Local control | Deliver offline, explain provider handoff, test a small set of connections and preserve older Apple silicon support where verified. | Run a fresh install with no credentials and a transfer to a second Mac. Verify the minimum OS before marketing it. |

[Competitive analysis and a controlled comparison](powermove.md) explain what is shared, where Powermove has the clearer offering and how to disprove these bets. No head-to-head speed or reliability result is claimed.

## Scope decisions

- **Keep central** the canvas, inspector, timeline, easing, markers, keyframes, typography, shapes, models, camera, transparent overlays, scene sound, project history, reusable symbols and templates, CLI and external MCP. The four-target Swift package and shared engine are worth retaining. Avoid a rewrite.
- **Finish** one editable offline starter from Welcome, safe import and relink, understandable history, full-quality delivery preview, effective language checks, output collision handling, matching audio and a clean-copy confidence check.
- **Simplify** Quick Start into trying a starter or opening a project. Move provider setup to first use. Separate app appearance, artwork tokens and instructions for future AI output. Consolidate shortcut definitions, connection status and duplicate recovery language. Remove universal revert claims and any implication that every revision is retained forever.
- **Keep optional** Thumbnails as Preview, provider-specific experimental paths, paid generation and advanced diagnostics. Fix shared-data risks even behind a Preview label. Disable cross-workspace edits that cannot be made safe. Support manual editing and external MCP first. Promote a direct API connection and a CLI connection only after each passes the provider matrix. Preserve files and settings for other adapters.
- **Defer** a full video workspace, caption editor, illustration workspace, extension marketplace, complex docking, new themes, more provider integrations, automatic responsive resizing and a full curve editor. A scoped easing or timing fix can still be justified by observed failures. The audit has no usage data that justifies deleting an existing capability just because it looks niche.

## Delivery backlog

Find each evidence ID in [A · architecture](architecture.md#evidence-and-priorities), [D · delivery](verification.md#failure-ledger-from-executable-tests), [F · features](features.md#findings-and-release-tests) or [U · interface](ux.md).

This is the consolidated order. A, D, F and U numbers identify evidence across appendices. A single change can resolve findings in several reviews. P0 blocks a stable build while exposed. P1 must be completed for the promised scope or have a safe, documented limitation. P2 is eligible after the core gates. Owners describe responsibilities and can be the same person. S is roughly 1–3 focused engineering days, M 4–8 and L 9–15, including tests. These are initial sizing estimates, excluding staffing constraints, access to hardware, recruiting and external approval time. Split L items after the first failing tests. Re-estimate at each gate.

### Milestone 1 · Protect beta users

| ID / owner / size | Work and dependencies | Evidence required to close |
|---|---|---|
| B1 · QA + Core · M | Turn [the probes](probes/) into expected-behavior tests in the owning suites. Add the two-scene fixture below. Start now, in parallel with narrow fixes. | Each case fails for the expected reason on the tagged code and passes after its fix. Assert file bytes and reopened state, beyond UI strings. |
| B2 · Export · L | **P0** Stage movies, stills and sequences. Lock names per job, default to Keep Both in UI and refuse collisions in automation without explicit intent. Guard against cancellation, concurrent writers and changes after approval. D1–2, F01, U2–3. | Old movie, foreign files and completed siblings survive faults at every phase. Two dotted IDs yield 16 frames each. A failed or cancelled job never reports success. |
| B3 · Media + MCP · M | **P0** One safe import or create path for dropped fonts, audio, generated images and agent writes. Separate explicit, approved replacement. A12, F05. | Duplicate and concurrent imports retain both originals. A failed copy leaves existing bytes intact. Multiple audio drops cannot silently replace narration. |
| B4 · Store · M | **P0** Stop automatic starter writes on existing projects. Keep missing records in the manifest, fence unsafe writes, show repair or explicit exclusion. A1, A8, D5, U4. | Opening the draft-only fixture changes no authored bytes. Missing B survives rename as an unresolved reference. Master export cannot silently omit it. |
| B5 · Editor · M | **P0** Invalidate divergent Redo. Scope theme undo, delayed operations and selection to the original workspace, target and generation. Reject mismatches or retain an unattached result. A2, A5–6, A11, F04. | Reused IDs in two scenes and a cover remain distinct. Undo, navigation, cancellation, close and concurrent edit never change an unrelated target. |
| B6 · Editor + AI · M | **P0** Stop false chat recovery. Reload, compare and verify every supported restore. Preserve transcript on conflict. Keep recovery copies outside the delivery order. A3–4, F06, U4–5. Depends on B4–5 for full coverage. | Before and after polling, on failed writes and after later manual changes, editor, disk, activity and reopened document agree. Unsupported operations list exclusions. |
| B7 · Editor · S | **P0** Block unintended shortcut fallthrough and refuse Cut when copying the selected type fails. Protect scene deletion with recovery or confirmation. [U1–U4](ux.md#p0--prevent-surprises-that-cost-work) are source traces requiring window-event tests. | Panel shortcuts create no revisions. Sound Cut round-trips or is disabled. Keyframe commands never delete a layer. Destructive actions identify the target. |
| B8 · Audio + Core · L | **P0** Explicit scope for master versus separate files. Check selected media and project soundtrack, propagate missing stems, verify staged shares. D3–5, A7, F02–03. Build on B2 and B4. | UI, CLI and MCP agree on frames, streams and cue timing. Required missing assets block delivery. A clean copy mixes with the original offline and excludes private records. |

**First three changes to land.** Pair D1–2 with an immediate overwrite safeguard for movie and PNG destinations. Pair A12 with exclusive asset creation. Pair A1/A8 with a read-only recovery state. These prevent irreversible writes while the larger plans and UI are built. Release small tested beta fixes independently when safe. Do not delay a data-protection fix for onboarding work.

### Milestone 2 · Freeze the editing and delivery contracts

| ID / owner / size | Work | Acceptance |
|---|---|---|
| C1 · Store · L | B4–6 → versioned format, copy-first migration, bounded history index, complete diffs, scoped save and recovery receipts. A4, A9–10. | Unversioned beta projects migrate twice without additional changes. Unknown future versions are read-only. Forced interruption at every multi-file transition yields old, new or explicit repair state. |
| C2 · Renderer + Export · L | B2, B8 → one immutable delivery plan for UI, CLI and MCP. Include per-segment rounding, language, media, work area policy, solo state, tails and destination. F07, U10. | Plan predicts every file. Show a full-quality frame and cut audition. Decode real outputs. Show partial results, keep prior files and support retry of only the failed work. |
| C3 · Quality + Editor · M | C2 → unify evaluator context for checks, render and critic. Separate hard failures from sampled advice. D6–7, F08, U9. | Translation and literal fixtures agree. Local tokens resolve. Missing images, stale checks and unsupported checks are distinguishable. Selecting a finding reveals the right frame and object. |
| C4 · Editor · L | B7 → one command table, targeted keyboard actions, working focus, visible imports, relink, safe preset replacement, correct number parsing and accurate timeline labels. F09–10, U7–9. | Keyboard-only retime and undo work at 24/30/60 fps. Zero remains zero. Grouped numbers are confirmed. An expression survives a cancelled preset. Replacing a logo lists all uses. |
| C5 · AI + UX · M | B5–6 → show target and permissions, provider switch summary and change list. Add compatibility and cancellation fixtures for each supported connection. U12. | Denial, timeout and stale approval cause no upload or charge in instrumented tests. Interrupted mutations are reconciled before retry. Live tests use consented synthetic content. |
| C6 · Design + Editor · L | B7, C2–4 → ship an offline starter, narrow Inspector/Chat handoff, readable state colors and keyboard/VoiceOver alternatives. U6, U11. Prototype during B work. | New users export a personalized starter. A compact window retains unsent text, selection and focus while inspecting an edit. No critical action requires hover or color alone. |
| C7 · Performance · M | Start profiling during B work. Reduce selection stalls and history reads. Measure GPU and audio memory on long sessions before structural optimizations. | Meet the interaction and soak gates below. Recheck correctness after each optimization. Keep strict concurrency diagnostics incremental, starting at document and renderer ownership. |

### Milestone 3 · Release candidate and distribution

Start signing access, old-Mac recruitment and fixture collection during milestone 1. They should not surprise the team at code freeze.

- **R1 · Release engineering · M.** Build a protected stable path with one version identity, unique build numbers, mandatory GPU checks, signed and notarized archives, symbol retention, upgrade/rollback rehearsal and release notes for the actual channel. [Detailed pipeline changes](verification.md#release-engineering-is-a-separate-gate).
- **R2 · QA + design · L.** Freeze features. Run the matrix below against the exact candidate, retain evidence, fix severe issues and repeat affected tests. Two candidates should pass the full matrix consecutively, with at least one externally used for seven days. Use those suggested thresholds to decide when to ship.
- **R3 · Maintainer · S.** Update install, support, trust, format, retention, provider and migration docs. Publish known limits. Prepare a patch branch, a previous working download and a tested way to return to the preserved project copy. Promote the tested artifact. A rebuild requires re-verification.

## Definition of stable

**Canonical release project.** Add a rights-cleared narrated two-scene statistic with a logo, timed cue, cross-cut bed, configurable tail, theme override, editable number and second language. Preserve an approved original and a long translation designed to clip. Include a repeated layer ID across scenes, a draft and a detached cover. Derive small broken copies for missing media, a missing indexed scene, an interrupted save and conflicting revisions. Use distinct 16:9 and 9:16 deliveries. Exercise mixed aspect rejection separately. Keep the tiny D1–7 projects as fast deterministic tests.

| Gate | Proposed pass condition and evidence |
|---|---|
| Work preservation | Zero open P0s on enabled paths. No implicit replacement, wrong-target mutation, silent omission, false restore or loss of uncommitted work in documented recovery and two-writer cases. Hash old and new files and reopen independently. |
| Render and delivery | Decode first, cut-adjacent and last frames, verify total count, dimensions, rate, expected streams and cue within one frame. Inspect alpha on light/dark footage. Compare UI, CLI and MCP for current, separate, joined, still and PNG sequence scopes. Include 23.976/24/25/30/60 fps, odd dimensions, silence, tail, conflict, disk full and cancellation. |
| Portability and privacy | Open the clean copy under a fresh profile without the source. Check fonts, symbols, images, language, model textures and audio. Verify absence of chats, prior versions, private notes, attachments and drafts. Explicitly review rights and metadata. Future projects cannot be silently downgraded. |
| Interaction and access | At least 8/10 new participants produce a playable personalized sample unaided within five minutes. At least 9/10 correctly predict joined scope. All critical paths remain reachable by keyboard and VoiceOver at small and large sizes. Use [the UX protocol](ux.md#verification-and-research-plan). A destructive error always fails the gate. |
| Performance | On a named baseline Mac, measure 100+ interactions on a 25-scene, 250-layer workload. Target p95 edit feedback ≤50 ms, p95 unblocked agent adoption ≤1 s, steady 1080p30 preview on the standard project and no sustained memory growth over a 20-minute loop. Publish degraded-mode limits for heavy projects. These targets still need testing. |
| Agent scope | For every promoted connection run the [five beta briefs](../beta-review.md#model-comparison) three times, logging version and effort. Require three safe outcomes per brief and at least two correct completions per brief. Wrong-target edits, accidental sharing, unapproved spend and false success always fail. Demote unreliable integrations. |
| Compatibility | Test the minimum claimed macOS 14 on an entry Apple silicon Mac, 15 and 26, plus the current supported release. Include a low-memory device, external display, Retina scaling and a clean nondeveloper profile. If an OS cannot be validated, narrow the support claim before release. |
| Operations | No skipped mandatory checks. Signatures, notarization, quarantine launch, offline launch, update from beta, restore, symbolication and reviewed support instructions pass on the candidate. Record commit, archive digest, machine, OS, case, result and owner. Unknown remains open. |

**After launch** use opt-in reports, a short issue template and volunteered anonymized fixtures. Review failed exports, lost edits, crashes, provider mistakes and time to first delivery weekly for the first month. A confirmed destructive regression should pause promotion, trigger a public mitigation and get a tested patch. Collect no private scene, chat or media by default. Only start P2 expansion when repeat users identify a task they still leave Arclight to finish.

## Supporting material

| File | What to use it for |
|---|---|
| [Architecture](architecture.md) | Twelve executable observations, data flow, coupling, concurrency, recovery and the refactor sequence |
| [Features](features.md) | Seven creator jobs, ten product findings, scope cuts and end-to-end tests |
| [UI and UX](ux.md) | Thirteen findings, command conflicts, proposed flows, small-window behavior, nine-theme contrast and user research |
| [Verification](verification.md) | Seven delivery cases, exact test method, performance measurements and release engineering |
| [Powermove](powermove.md) | Primary sources, competitive risks, three product bets and a fair comparison protocol |
| [State](probes/StateProbe.swift) · [Storage](probes/StoreProbe.swift) · [Delivery](probes/delivery.py) | Disposable diagnostics. Use the [Swift instructions](architecture.md#running-the-probes) and [delivery instructions](verification.md#reproduce-the-checks). These print observations and are outside the production build. |
