# Sound design for animation in Arclight

Sound design is still in development. This exercise uses the audio tools available in the beta.

Open a copy of [Alpes](../Examples/social-vertical.arclight) and play the eight-second scene. It starts silent. The goal is to make the train feel as if it passes you on the bridge, even with your eyes closed.

## Build a train pass

Use recordings you own or have permission to use. Keep each sound on a separate clip so you can adjust the timing by ear.

| Time | Picture | Sound to try |
| --- | --- | --- |
| 0–1 s | Empty bridge | Start with a quiet valley ambience. Fade in a low rumble just before the locomotive appears. |
| 1–4 s | The train enters from the left | Bring up the wheels. Try two closely spaced clicks followed by a longer gap to suggest a pair of axles. |
| Around 4 s | The carriages fill the bridge | Let the rhythm peak. Mute the rumble briefly to hear what it contributes. |
| 4–8 s | The train clears the right edge | Fade the wheels into the distance. Leave the ambience audible after the last carriage disappears. |

With built-in chat or an [MCP agent](../README.md#connect-an-ai-agent), try this short brief for a first pass using only local synthesis.

> Watch the train in Alpes. Use quiet, paired ticks for the wheels and a low swell under the crossing. Keep the first and last half-second quiet. Use only on-device synthesis. Leave the picture untouched and keep each cue editable. Skip music and narration.

For a subtler version, remove every other pair of ticks. Listen again before adding another sound.

## Check the mix

- **Timing.** Use the waveform and timeline markers to compare a cue with the movement. Try moving it two frames earlier and listen at normal speed.
- **Dialogue.** If you add narration, listen for words that disappear under the wheels. Lower the competing clip or use ducking to bring it down during speech.
- **Export.** Export an MP4 and listen through the last second. A PNG sequence or GIF contains no audio.

For an agent workflow, request `mix_check` to measure levels and `audio_audit` to flag speech overlap or repeated cues. Here the wheel rhythm repeats deliberately. Listen before removing a flagged cue.

For longer edits, see the [project soundtrack example](next-release.md#sound-design) for gain automation, ducking and audio tails across scenes. The [scene format reference](scene-format.md#sound-object) lists individual clip properties.
