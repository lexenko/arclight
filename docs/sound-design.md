# Sound design for animation in Arclight

## Find and edit a sound

Open **Sound** (⌘3). **Score** contains music, **Foley** contains effects, **Ambience** is the background
and **Voice** carries speech. If the scene is silent, **Library** opens first. Choose a sound family or search
by name or description. Click a sound’s name or waveform to preview it. Return plays or stops the
first result. The **Preview** level only affects what you hear in the library. Click **+** to add a sound
at the playhead or choose **Import** for a recording.

In a large arrangement, each group starts as a waveform. Click a group to open it or **Show tracks**
to expand the whole arrangement. Use the track count above the names to jump to a group, enlarge the
timeline, show automation or show empty groups. The **Clips** list works even with the groups folded.

- **Hear one part.** Select a name in **Clips** without moving the playhead. Click its icon to solo it, then click again to hear the mix.
  **Go to first cue** skips the silence before a scheduled entrance.
- **Move a whole clip.** Drag its middle to move it or an edge to trim it. Set gain, pan and fades in **Clip**.
- **Edit a note or hit.** Click the count in **Clips** or on a track, or choose **Edit** in the inspector. Drag an event
  to change its time or pitch. Drag an edge to adjust length. For exact changes, type the time, length,
  pitch or level on the left. Use **Duplicate**, **Delete** or Option-click an empty spot to add an event.
  The instrument menu in **Clip** changes the sound of the part while keeping its notes. **Tracks** returns
  to the arrangement. Undo with ⌘Z.
- **Separate a recording.** On eligible Foley tracks, **Split** separates sounds at silent gaps. Right-click a
  recording and choose **Split here** to cut at a specific point. Each piece still uses the original recording.

The note editor needs a saved performance. A single imported mix has no separate notes or instruments.
Looping, reversed and texture clips use the clip controls. Some recorded hits have a natural length
until you set one. A dimmed event can be silent because the clip is muted or its automation is at zero.

## Direct a Moment

1. Open **Direct a Moment** (⇧R) and click **Choose layers & sounds**. Check items in **Picture**,
   **Foley** and **Score**. Your picks carry across tabs and times. Click a time to find the cue.
   Click **Use selection**.
2. Describe the change, for example “Move the title up 20 pixels and lower the paper sound by 3 dB.”
   Click **Preview with AI**. The model receives text and properties of the selected items.
   Local presets work without AI.
3. Play **Before** and **Proposed**. **Apply** commits the changes in one undo step. Discard keeps the original.

Sound changes here affect whole selected clips. For one note or hit, use the count on its track.
Shift-dragging the ruler without choosing items targets complete Foley clips in the passage.
For new sounds, a rewritten score or a review of the actual picture and audio, use the main chat.

## Compare mixes

In **Sound**, use **S** to listen to a group alone. **M** mutes that group in playback and export.

1. Open **Mix → … → Save mix for A/B** before changing the mix. Move a row’s fader or drag a clip’s gain and fade handles.
2. Choose a **Shared room** to put several sounds in one space. Select a clip, open **Tone & space** and lower its **Send** to bring it closer. For scenes longer than three minutes, streaming playback omits the room return and approximates loop transitions. Check the export.
3. For a continuous bed, open **Timing & repeat** and choose **Repeat in scene → To end** or **For time**. Adjust **Loop crossfade** to smooth the seam. Use zero for a precisely cut beat. **Preview loop** only repeats the listening range.
4. Shift-drag over a moment. From **…** at the right end of the playback controls, open **Sound requests** and pick an action. Click the draft in Chat to edit it or inspect **Timeline details**. Add what the viewer should notice, then send it.
5. Switch between A and the current edit with **⇧⌘B**. Check the loudness matching status before deciding which version works. Open the comparison options and choose **End comparison** to keep the current edit. A/B follows your selection, then the enabled playback loop if you clear the selection. Above three minutes it previews up to 30 seconds with room decay. The export applies the full scene’s loudness target. This short preview skips that normalization.

If a cue feels wrong for a shot, choose **Sound requests → Match sound to picture**. It prepares a chat draft and saves the current mix as A when Sound Studio is open and A is empty. Existing snapshots stay intact. Choosing Whole scene for Match or Re-balance overrides a selection. With no selection, the request covers up to six seconds around the playhead unless you choose the whole scene. Listen to A and B after the edit. **Ask to preserve voice** is on by default.

If you like the music and want to change how movement feels, shift-drag a range and choose **Sound requests → Shape movement sound**. The draft asks for Foley edits only and saves A if empty. With no range selected, Sound Studio selects up to six seconds around the chosen moment. You can also type a request in chat. It includes the selected range and which comparison side you selected. The saved A audio stays in the editor.

Try a note like “Let the footsteps stop before the door opens. Keep hearing the space beyond it.
Bring the same rhythm back in the score when we see who’s there.”

For agent edits, `sound_score` previews harmony, timing and parts before committing editable clips.
`sound_morph` turns a recorded gesture into pitched layers. `sound_bridge` carries a sound across a joined cut.
Recheck bridges after changing scene lengths. Use `mix_check` with `joined:true` to measure the whole soundtrack.
An optional `arc` on `mix_check` or `review_cut` checks music coverage, quiet intervals and possible masking.
For paid generation, `sound_generate` with `dryRun:true` previews the request locally. A real submission still needs approval.

## Start with a product

Open a copy of [Still Life](../Examples/still-life.arclight). Watch the camera move. A change in viewpoint can be silent. A mechanical movement has a source, a distance and a point of contact. Ask the agent to make the difference audible.

> Give this product reveal a sound pass. Use the bundled recordings. Keep the picture intact, leave each cue editable and avoid music. Check whether the hero gesture reads when I close my eyes.

Play it twice. First listen for what seems to move and how heavy it feels. Then check sync against the image. Mute any continuous layer. What do you lose?

For different surfaces, search for `soft`, `creamy`, `wet`, `squeeze`, `cap` or `mechanism`. Listen to the release as well as the attack. Liquid pouring into a bottle has a different weight from lotion rubbed into skin.

## Direct the sound from the timeline

Right-click the waveform at the problem and choose **Add note…**. For a selected clip, choose **… → Add note to Chat** in its inspector or **Add note** above the composer. Each note captures a scene, clip, file and time range. A point inside the clip identifies the exact moment. Add several notes to one message. The comment attaches text only.

For a lighter arrangement, open **Source & advanced** and set **Play from intensity** on individual supporting sounds. **Sparse** keeps the essential sounds. **Balanced** adds supporting lines. **Full** includes optional flourishes. Use the sliders menu beside **Sounds** to switch the whole scene. Changes are local and undoable. Untagged sounds, the reference track and voice clips remain in every arrangement. Manual mute still applies. The switch appears once there are optional parts. Older builds ignore the arrangement and can drop these settings when saving.

## Play a gesture

For a surface that changes as it moves, try this argument to `sound_phrase`. It reads different fragments of the same recording, changing pressure, pitch and pan along a curve. Each point gives seconds relative to the part, pressure from zero to one, optional semitones and optional pan. The last point ends the gesture. Use a local Foley voice or an asset and slice. The same curve produces the same performance.

```json
{"scene":"main","parts":[{"id":"glide","at":0,"voice":"foley-cloth","texture":{"grain":0.06,"density":100,"peak":-18,"curve":[[0,0,-4,-0.4],[0.42,1,2,0],[0.9,0,-6,0.4]]}}]}
```

Keep distinct contacts in a separate part if they need to survive a change in texture.

For a typing shot, use `sound_fit {"scene":"main","gesture":"keys","node":"message"}` with a forward character reveal. If a separate stepped caret or mask sets the rhythm, pass `"cursor":"caret-layer-id"` in place of `node`. The first x key establishes the resting pose. Each new position contributes one contact on its first visible frame. For irregular typing you can also supply `times` in scene seconds. For a continuous drawn stroke, try `sound_fit {"scene":"main","gesture":"trace","at":1,"duration":0.8}`. Each places a single WAV clip edited from recordings generated with Sound. Listen to the underlying material with `audio_listen` and take `keys` or `trace`. Refit if the internal timing changes. The response to a graphic can also be silence.

Search `sound_search {"query":"motion","source":"local"}` for five edited Sound recordings. Audition a transfer, separation, expansion, landing or pressure change. Use `sound_import` with `contact_at` to align the marked action, or use a `motion-` ID as a voice in `sound_phrase` for repeated gestures. Check what the sound implies. A click can suggest someone pressed a control when it only appeared.

`review_cut` flags possible short last lines, repeated drawing textures and some rapid transitions or panel openings over music with no nearby effects. These are invitations to inspect a particular moment. Keep intentional pauses and let the score carry a change when it already lands.

The offline library includes four finished instrumental tracks generated with Sound. Try
`sound_search {"kind":"music","source":"local","query":""}` for the recordings and timing notes.
**Fold** has spacious plucked phrases, **Distance** has a low pulse, **Stride** has a lively groove and **Relay** pairs short bass calls with a dry beat.
Use `sound_import` with a scene and the returned ID to add an editable music clip. The voice track stays intact.
These are existing recordings that work without a subscription or a plug-in in the editor.

> Score this motion from scratch. Let the main gesture shape both the music and the sound effects. Keep the picture intact. Use only the built-in recordings and leave the parts editable.

On a silent film, a general request for sound design leaves room for an original musical idea. Say “effects only” to keep music out. Existing tracks and project direction still matter.

The [scoring guide](../Prompts/Practice/Knowledge/scoring.md) calls for two readings of the same moment. Use `sound_sketch` to play them against one set of frames before editing. Each reading lasts 0.5–7 seconds and combines up to four parts from the [bundled instruments](../Prompts/Practice/Library/Instruments/README.md) and Foley. Times start at zero inside the excerpt. No project recordings are used.

```json
{"scene":"main","start":1,"duration":2,"a":[{"voice":"pizz","notes":[[0,48,-16],[0.24,55,-20],[0.8,60,-15]]},{"voice":"wood","notes":[[0.8,-4,-18]]}],"b":[{"voice":"cello","notes":[[0.1,48,-15,1.6]]}]}
```

The model gets frames and peak levels for twelve intervals. With audio input it also gets a loudness-matched mono WAV, A then B with a quarter-second gap. This gain adjustment affects only the comparison. Move the chosen parts to the scene timeline with `at`, then check balances in context.

Use `sound_phrase` to commit parts together. Each becomes a separate WAV clip with its performance saved in the scene. Playback and export use the WAV. One revision can save up to 12 parts of up to 60 seconds each. Assign `"role":"music"` to each score part so that it appears on **Score**. New parts default to **Foley**.

```json
{
  "scene":"main",
  "parts":[
    {"id":"reach","voice":"pizz","role":"music","notes":[[0,48,-16],[0.24,55,-20],[0.39,60,-22]]},
    {"id":"catch","voice":"foley-pad","at":0.39,"notes":[[0,0,-18],[0.085,-3,-25]]}
  ]
}
```

Every note has a contact time relative to the clip, pitch and peak level in dBFS. Two optional values set duration and pan. A duration of zero lets the recording ring out. Set `bpm` to measure contacts and durations in beats. The clip start `at` stays in seconds. Play pitched instruments with MIDI numbers, percussion and Foley with relative semitones. To reuse part of an audio asset in the project, replace `voice` with `sample` and `slice` (start, contact, end in source seconds). A change in pitch changes playback speed too.

Try `{"scene":"main","parts":[{"id":"reach","voice":"harp","replace":true}]}` to change the performer while retaining the notes, tempo and mix. Use `scene_get` with `section:"sounds"` and `detail:"full"` to retrieve the score before rewriting notes. Keep the original sample in the project for later edits. The tool accepts up to 256 events in 60 seconds per part, 12 parts and 180 seconds of combined clip length per call. Split longer scores at phrase boundaries.

### Choose an instrument

In **Sound**, click the note count for a part to edit its notes or change the instrument. The instrument picker keeps the written notes, timing and level. An instrument outside your part’s range is dimmed. Six new recorded instruments are under **Played** and three modeled voices are under **Synthesized**. All work offline.

| In the editor | Voice | MIDI range | Listen for |
| --- | --- | --- | --- |
| Nylon guitar | `nylon` | 40–84 | Pluck on a classical guitar |
| Steel-string guitar | `steel` | 40–84 | Steel strings on an acoustic body |
| Tenor sax | `sax` | 44–80 | Two recorded breath pressures |
| Harmonica | `harmonica` | 48–96 | Chromatic free reeds |
| Vibraphone | `vibraphone` | 55–89 | Soft mallets at two dynamics |
| Kalimba | `kalimba` | 44–79 | Plucked metal tines |
| Electric guitar | `guitar` | 40–84 | A distinct pick attack followed by a ringing string |
| Synth bass | `synthbass` | 24–60 | More upper harmonics on accented notes |
| Pulse lead | `lead` | 45–88 | A changing pulse width and delayed vibrato on held notes |

An agent can list the playable voices and their ranges with `sound_search {"query":"instruments","source":"local"}`. The **Recorded MIDI roots** section lists the original pitches. **Stereo MIDI** and **Synthesized MIDI** list playable ranges. Search for `acoustic guitar` to see both acoustic players or `guitar` to compare all three. Use `sound_phrase` to play them. For an existing recording to import, use `kind:"sfx"` or `kind:"music"`.

For an open brief, try two readings of the same action. Change who carries the phrase and where the pulse falls. If the brief already names the instrument or the groove, keep it and vary the phrasing.

### Recorded instruments

For short strings use `spiccato`. Repeated pitches alternate two bow strokes at each dynamic. For a sustained line try `violins` above the cellos (`arco`) or `horn` for a different attack. `upright` supplies a recorded piano. See the [instrument ranges and recording credits](../Prompts/Practice/Library/Instruments/README.md).

Try the busiest four to seven seconds with the picture before scoring a whole cut. Listen through the end of each note. Two parts that follow every pitch and attack can sound like a single, louder instrument. Try leaving room for an answer in the second part. If a tiny mechanical sound disappears, decide whether it needs to draw attention before raising its level.

## Check a first pass

Start each test in a separate copy of the silent scene with a fresh chat. Remove any original audio assets and notes before the run. Use the same request for contrasting scenes. Keep the first complete pass, timestamped edits and the exported mix. Log assistance, approvals and unavailable tools. The recording library and rendering are local. The chat model can still require a network connection.

1. Watch once in silence. Identify two moments when attention or effort changes and one interval where the picture needs room.
2. Listen without the picture. Describe the implied character, material, distance and turning point. Watch again. What was misleading?
3. Mute the prominent part over the same interval. Does something important disappear? Try swapping the score between films. If both still work equally well, look for a stronger relationship to movement.
4. Only after freezing the first pass compare to a reference at matched loudness. Record separate judgments for sync, performance, fit and unnecessary detail. Retain disagreements and failed runs. Passing technical checks alone says nothing about a listener's preference.

## What reaches the model

The built-in Codex connection checks the selected model’s declared input modalities. When audio is listed, `audio_listen` can send a mono WAV excerpt of up to 15 seconds to that chat. Other MCP clients with audio support can opt in at server launch with `arclight mcp --audio-input`. Only enable it if the client forwards MCP audio blocks and the model can consume them.

- `audio_listen {"take":"foley-cream"}` auditions a bundled recording.
- `audio_listen {"scene":"main","scope":"foley"}` solos tracks matching the bundled originals by content. It reports excluded tracks, including printed phrases. Their ducking is also excluded.
- `audio_listen {"scene":"main","start":0,"duration":3}` auditions the scene. Sending project recordings requires approval. In the editor, choose **Allow once** or **Allow for this reply**. The latter covers up to ten requests (including this one) for the same scene on this connection, including subsequent edits. It expires when the reply ends or is stopped. Each request remains limited to 15 seconds. In Codex, **Allow audio for this chat** also covers other scenes and drafts across replies on this connection. Revoke it above the chat. Separate provider reviews always require their own approval. This is a scene render, excluding project-level soundtrack and tails. Judge stereo and the full joined mix in playback.

To isolate the score, use `audio_listen {"scene":"main","scope":"music","start":0,"duration":4}`. This plays the Score stem with its room and ducking. It requires project audio permission. Add `"compare":true,"picture":true` to hear the same passage twice at matched loudness, first the full mix and then the score alone. Listen again to the complete mix after making edits. A solo cannot establish how the music sits against the effects.

To try another instrument against the same picture before changing the scene, use
`audio_listen {"scene":"main","start":0,"duration":3,"picture":true,"compare":true,"recast":{"id":"reach","voice":"piano"}}`.
Use an actual part ID from your scene. You can substitute `"omit":["reach"]` for `"recast"` to hear the mix
without a part. The comparison plays the original and alternative at matched loudness in one 0.5–7 second
window. It uses the same listening permission and leaves the project unchanged.

To check several edits together, use `audio_listen {"scene":"main","picture":true,"windows":[[0,2.5],[6,3]]}`. Each pair gives the start and duration in seconds. Two to four excerpts share one scene master and one approval decision when required. The 15-second budget includes 0.15 seconds of silence between excerpts. Frame labels show WAV and scene times. A mix report can identify the last revision returned in this connection. Only the receiving client can confirm that it actually heard the audio.

For local-only processing, skip chat auditions. Without confirmed audio input the tool is hidden. The agent still has timing, source descriptions, `audio_analyze`, `mix_check` and `audio_audit`. These cannot establish what the result feels like. A listening note flags a quiet short accent against speech for comparison. It never changes the gain. The separate `audio_review` service requires its own setup and approval.

## Practice distance with a moving subject

Open a copy of [Alpes](../Examples/social-vertical.arclight) and play the eight-second scene. It starts silent. The goal is to make the train feel as if it passes you on the bridge, even with your eyes closed.


Use recordings you own or have permission to use. Keep each sound on a separate clip so you can adjust the timing by ear.

| Time | Picture | Sound to try |
| --- | --- | --- |
| 0–1 s | Empty bridge | Start with a quiet valley ambience. Fade in a low rumble just before the locomotive appears. |
| 1–4 s | The train enters from the left | Bring up the wheels. Try two closely spaced clicks followed by a longer gap to suggest a pair of axles. |
| Around 4 s | The carriages fill the bridge | Let the rhythm peak. Mute the rumble briefly to hear what it contributes. |
| 4–8 s | The train clears the right edge | Fade the wheels into the distance. Leave the ambience audible after the last carriage disappears. |

With built-in chat or an [MCP agent](agents.md#connect-an-ai-agent), try a first pass without network search.

> Watch the train in Alpes. Make the distance change as it crosses. Use only the project's own sounds and the bundled recordings. Leave the picture untouched and each cue editable. Skip music and narration.

Try removing one layer. Does the train still feel close to the viewer at the crossing?

## Finding a recording

`guide("sound")` routes to [Foley](../Prompts/Practice/Knowledge/foley.md), [spotting](../Prompts/Practice/Knowledge/spotting.md), [meaning](../Prompts/Practice/Knowledge/sound_meaning.md) and [mixing](../Prompts/Practice/Knowledge/mixing.md). The local collection has [per-take credits and editing notes](../Prompts/Practice/Library/Foley/README.md).

- `sound_search {"query":"","source":"local"}` browses included recordings. Use short English action or material terms to narrow it. Local search never contacts Openverse. The chat model itself can still require a network connection.
- `source:"auto"` checks local matches first and sends the query to Openverse on a miss. Use `source:"online"` to look beyond the included recordings. Verify licensing for your use. Music searches skip the Foley library.
- `sound_import {"sound":"foley-leaf","scene":"main","contact_at":1.7,"level":-9}` places a page turn with its marked contact at 1.7 seconds. The lead-in starts earlier. Use `at` instead for an unmarked clip or when placing by file start. A negative start clips the lead-in at time zero.
- On an effect `level` sets the loudest short window of the processed slice relative to the integrated scene reference before ducking. Without a reference the baseline is −16 LUFS, lowered to the integrated level of the first quieter overlapping music clip for sources up to three minutes long. That number is a gain reference, independent of the export loudness target. Check the resulting gain and the sum in context.

## Check sound against motion

For repeated contacts, [check the timing of the rendered attacks](sync-check.md). Give the tool the visible contact times and the IDs of the relevant clips. A long swell or soft entry may have no detectable attack.

For continuous action, try `review_cut`. On scenes from 5 seconds to 3 minutes it can show a second strip of frames around changes in direction, even when the only sounds are effects or ambience. Compare the journey with the arrival. A coat might keep rustling as a hand stops moving. A pause in the sound might be the point of the shot.

When there is an editable score, `mix_check` and `review_cut` can flag parts that double each other, repeated short gates on synthesized strings and effects with strong attacks over music. Treat the suggested passage as a place to listen. Those choices may be intentional.

The passage report measures separate tracks before the shared room and final mastering. A low reading cannot tell you whether a cue feels distant, disappears behind another sound or belongs in the shot. Play the full mix with the picture before adjusting it.

Try `mix_check {"scene":"main","picture":true,"from":1,"to":3}`. The eight pictures sample the centres of equal intervals. Each vertical guide locates that sample on the spectrum and loudness plot. The white trace in each clip lane shows its post-effect peak envelope, including any quiet lead-in. Narrow the interval to see a short action. Scene loudness and master peaks still cover the entire scene.

For a direct comparison use `audio_listen {"scene":"main","start":0,"duration":4,"compare":true,"omit":["layer-id"]}`. This sends two level-matched readings of the same 0.5–7 seconds, first the mix and then the version without those layers. This needs consent even for bundled sources. Check the finished mix at its real level after editing.

Try `omit:["layer-id"]` on a single scene in `mix_check` or `audio_listen`. Use actual sound ids. This recomputes a temporary mix with those sounds removed and keeps the scene reference. It writes no project edits. Compare the same interval. Does the motion feel less precise or lighter? Does removing a layer make the picture easier to follow? No amount of visible waveform detail can answer those questions on its own.

## Check the mix

- **Timing.** Use the waveform and timeline markers to compare a cue with the movement. Try moving it two frames earlier and listen at normal speed.
- **Dialogue.** If you add narration, listen for words that disappear under the wheels. Lower the competing clip or use ducking to bring it down during speech.
- **Export.** Export an MP4 and listen through the last second. A PNG sequence or GIF contains no audio.

For an agent workflow, request `mix_check` to measure levels and `audio_audit` to flag speech overlap or repeated cues. Here the wheel rhythm repeats deliberately. Listen before removing a flagged cue.

For longer edits, see the [project soundtrack example](next-release.md#sound-design) for gain automation, ducking and audio tails across scenes. The [scene format reference](scene-format.md#sound-object) lists individual clip properties.
