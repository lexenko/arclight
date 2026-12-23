# Sound design for animation in Arclight

Sound design support is incomplete. This exercise uses the audio tools available in the beta.

Open a copy of [Alpes](../Examples/social-vertical.arclight) and play the eight-second scene. It starts silent. The goal is to make the train feel as if it passes you on the bridge, even with your eyes closed.

## Build a train pass

Use recordings you own or have permission to use. Keep each sound on a separate clip so you can adjust the timing by ear.

| Time | Picture | Sound to try |
| --- | --- | --- |
| 0–1 s | Empty bridge | Start with a quiet valley ambience. Fade in a low rumble just before the locomotive appears. |
| 1–4 s | The train enters from the left | Bring up the wheels. Try two closely spaced clicks followed by a longer gap to suggest a pair of axles. |
| Around 4 s | The carriages fill the bridge | Let the rhythm peak. Mute the rumble briefly to hear what it contributes. |
| 4–8 s | The train clears the right edge | Fade the wheels into the distance. Leave the ambience audible after the last carriage disappears. |

With built-in chat or an [MCP agent](../README.md#connect-an-ai-agent), try a first pass without network search.

> Watch the train in Alpes. Make the distance change as it crosses. Use only the project's own sounds and the bundled recordings. Leave the picture untouched and each cue editable. Skip music and narration.

Try removing one layer. Does the train still feel close to the viewer at the crossing?

## Finding a recording

`guide("sound")` routes to [Foley](../Prompts/Practice/Knowledge/foley.md), [spotting](../Prompts/Practice/Knowledge/spotting.md), [meaning](../Prompts/Practice/Knowledge/sound_meaning.md) and [mixing](../Prompts/Practice/Knowledge/mixing.md). The local collection has [per-take credits and editing notes](../Prompts/Practice/Library/Foley/README.md).

- `sound_search {"query":"","source":"local"}` browses included recordings. Use short English action or material terms to narrow it. Local search never contacts Openverse. The chat model itself can still require a network connection.
- `source:"auto"` checks local matches first and sends the query to Openverse on a miss. Use `source:"online"` to look beyond the included recordings. Verify licensing for your use. Music searches skip the Foley library.
- `sound_import {"sound":"foley-leaf","scene":"main","contact_at":1.7,"level":-9}` places a page turn with its marked contact at 1.7 seconds. The lead-in starts earlier. Use `at` instead for an unmarked clip or when placing by file start. A negative start clips the lead-in at time zero.
- On an effect `level` sets the loudest short window of the processed slice relative to the integrated scene reference before ducking. Without a reference the baseline is −16 LUFS. That number is a gain reference, independent of the export loudness target. Check the resulting gain and the sum in context.

## Check the mix

- **Timing.** Use the waveform and timeline markers to compare a cue with the movement. Try moving it two frames earlier and listen at normal speed.
- **Dialogue.** If you add narration, listen for words that disappear under the wheels. Lower the competing clip or use ducking to bring it down during speech.
- **Export.** Export an MP4 and listen through the last second. A PNG sequence or GIF contains no audio.

For an agent workflow, request `mix_check` to measure levels and `audio_audit` to flag speech overlap or repeated cues. Here the wheel rhythm repeats deliberately. Listen before removing a flagged cue.

For longer edits, see the [project soundtrack example](next-release.md#sound-design) for gain automation, ducking and audio tails across scenes. The [scene format reference](scene-format.md#sound-object) lists individual clip properties.
