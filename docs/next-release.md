# Arclight beta notes for sound design, animation and AI editing

This build keeps older projects readable. Project soundtracks, tails, camera motion, texture effects and 2D shutter sampling are opt-in. Existing project files need no migration.

## Sound design

Confirm who supplies voice and music and whether the brief calls for sparse accents or a continuous soundscape. Save those decisions with `project_update`. A project can have a soundtrack like this one.

```json
{
  "audioDirection": {"mode":"spots","externalVoice":true,"externalMusic":false},
  "soundTail": 0.35,
  "soundtrack": [
    {"role":"voice","src":"narration.wav"},
    {"role":"music","src":"bed.wav","duck":9,"width":0.9,"eq":[-2,0,1],"automation":[[0,0],[0.5,1]]}
  ]
}
```

- Soundtrack clips use absolute time in a joined export. The array replaces the existing tracks. An empty array clears them and resets the tail unless a new tail is specified. A single-scene export uses the scene mix alone.
- The tail can extend audio 0–10 seconds across cuts and past the final video frame. Use zero when the delivery duration must match the last frame. Gain automation runs on the processed file clock before trimming. EQ uses low, mid and high gains in dB.
- Use `audio_analyze` for onset and level guidance. Missing tracks and decode failures raise errors. Recorded silence remains valid. Explicit voice replacement reports a restore operation.
- Run `mix_check {"scenes":["*"]}` after edits and `mix_check {"joined":true}` for the joined master when using stems or tails. The first checks individual scenes and continuity. The second measures the final sum. Use `audio_audit` for marker proximity, repeated endings and speech conflicts. These checks cannot judge taste.
- [Audition sound in chat](sound-design.md#what-reaches-the-model) with `audio_listen` when the model and client support audio input. Project recordings require explicit approval. Clients without audio input retain local measurements. The bundled library includes mechanical, soft, creamy and wet sounds.
- `audio_review` sends one approved excerpt of at most 15 seconds to an audio-capable Alibaba endpoint. It accepts one asset or scene, a start and a duration. Its mono 16 kHz conversion cannot assess stereo width. Account and region support need live confirmation. No automatic paid fallback is provided. `audio_jobs` tracks successful generated audio and marks unavailable prices.

## Project context and cost

- Start with `scene_get {"scenes":["*"],"detail":"tree"}`. Use `section` to select nodes, sounds or meta. Request full JSON only where precision matters.
- Send `scene_apply` an edits array with scene, rev and ops on every entry. Partial success is the default. With strict enabled, a validation failure prevents all writes. Cancellation and disk failures can leave earlier commits intact. Retry only unsaved scenes after checking their revisions.
- A pending choice survives a separate status question. Select **Reply to choice** for a typed answer. Failed previews offer a retry. Context changes are sent incrementally to a continuing backend. Provider changes use a bounded handoff.
- Use file paths for artwork and SVG import. Bulky saved tool inputs are elided. The API keeps the two most recent rounds of tool images in requests, preserving user attachments. Less common editor tools are discoverable through `workspace_tool`.
- Codex launches with reduced host features. Hermes permission checks reject unrelated tools. Provider configuration is preserved, so custom MCP servers and tools outside the ACP permission flow can remain available. This is a reduction in tool exposure, not a separate OS sandbox.

## Visual direction and inspection

Save approved references, prompt preferences, pipeline and asset strategy with `style_set`. Use `free-first` to avoid automatic paid routing. An explicit model overrides the strategy. Reference uploads require explicit permission. A provider without conditioning support reports that it omitted the files.

Use `render_frames {"shots":[{"scene":"intro","times":[0.3,1.8]},{"scene":"detail","times":[0.1]}]}` to check continuity. The sheet accepts six scenes and twelve frames. Inline previews have a 1280 px long-edge limit. Save the sheet for all rendered pixels. For native inspection, supply a single scene, time and either a focus node or a region in top-left canvas coordinates.

Use group effects to composite a subtree once. Group cameras support pan, zoom and per-layer parallax. The nearest camera controls each descendant. Set step to 2 for held poses. Enable post.motionBlur.overlay with multiple samples to integrate 2D motion in full-quality renders. Text supports wrapped styled runs. Cubic strokes use c1, c2, to and trim. See the [generated scene reference](scene-format.md) for field definitions.

The critic samples visible frames for image scaling, aspect ratio, text contrast and competing motion. Brief events between samples, 3D imagery and alternate image variants still need inspection. Warnings are advisory.

## Verification and measurement

The synthetic 24-scene replay retrieved the tree in one request and 1,199 response bytes. Separate outline reads required 24 requests and 4,412 bytes. The tree intentionally omits property detail. This measures a discovery step, not total session cost. The replay also covers a revision conflict, sound edit, mix plot and backend switch. Provider token counts and billed spend are unavailable offline.

Run `swift test --no-parallel -Xswiftc -warnings-as-errors`, `swift format lint --strict --parallel -r Sources Tests Scripts Package.swift` and `Scripts/verify.sh --smoke` with full Xcode selected. Remote generation tests use fixtures. Before public release, review representative work at delivery resolution and listen across scene cuts on speakers and headphones.
