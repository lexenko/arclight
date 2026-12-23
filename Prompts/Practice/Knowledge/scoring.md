# Scoring · give the movement a voice

A shape has no prescribed sound. What would you miss if it went quiet? Imagine a way to play its movement. The same action might feel like a thumb catching a string or a weight gathering speed. Commit to the reading that serves this piece.

## Try it

Watch the strongest passage silently. Tap the change you remember. Then tap a pulse through it. Does the action arrive on a beat, pull against it, interrupt it, or start a different rhythm? Find two or three decisive times before committing to a tempo. At 60 × beats / elapsed seconds a pulse connects two anchors. A phrase can breathe freely between anchors. Preserve a supplied track's timing.

Let something cross the boundary between score and effects. A sound of contact can establish the pulse. A change in material can take over the melody. A note may finish a scattered gesture as it becomes readable. A brief withdrawal can make a tiny detail feel enormous. In [BrightDrop](https://www.antfood.com/work/brightdrop) everyday events participate in the score. [BUCK’s iMac film](https://www.antfood.com/work/apple-imac) changes texture rapidly while the beat gives the changes a direction. Invent a relationship specific to this film.

## Compose a testable idea

Find a signature in the way the subject moves. Sing its contour with your mouth. What does it cost this performer to start, to change direction, to stop? Let that effort determine the shape, length and spacing of sounds. Cast a voice for its behaviour. Check its associations. Does a premium object become a toy, or an intimate detail a trailer?

Use sound_sketch {scene,start,duration,a:[{voice,notes},…],b:[{voice,notes},…]} for two readings of the SAME 0.5–7 seconds. Choose enough time to approach and leave the turn. Each starts at local zero and can combine 1–4 bundled parts with the notation below, including bpm or texture. No ids, at, effects, samples or project audio. Frames share an axis with interval peaks. Audio-capable chats also get A and B at matched loudness with 0.25s between them. Otherwise compare timing and dynamics only. No edit is made. Carry the winning performance into sound_phrase with at set to the scene start of this excerpt. Reassess its level against the other tracks.

## Develop the idea

What should the listener expect the second time? Keep a recognizable interval, rhythm or material. Change the answer as the picture changes. Try letting a physical gesture start a theme that a player completes, or let a texture absorb the last note. When energy builds, test withholding an expected attack. Give the ending enough room to register. A loop that ignores the turn has lost the story.

Choose a foreground. Give it body, space and contrast. Let concurrent layers fuse into one cause. If another voice joins, what can it say that the first cannot? Check whether doubling every visible event makes the piece hurry. A held line can give fast cuts a single direction. Shape individual lengths and velocities like a player. When a performer returns, consider changing register, articulation or distance. Preserve the detail that made the sketch work.

## Perform

Use sound_phrase for short scored lines, repeated gestures or transforming an existing sound. No fee or network. Use sound_import for a single recording. Respect scope for music. Use an existing or authorised generated performance for sustained, expressive playing that individual notes cannot deliver.

- Supply scene and parts. One part = one named sound with id, voice, notes, optional at in scene seconds and optional role (music or sfx). Place independent lines together. Use replace:true with the same id and full revised notes for an existing phrase. To recast it keep id, replace:true and voice alone. Read the phrase in scene_get section sounds detail full. Clip mix controls persist. Leave the reference track alone.
- Notes are [time, pitch, peak dBFS, gate, pan]. Last two optional. Time starts at part at (default 0). Gate 0 plays the natural decay. Times and gates are seconds unless the part has bpm, then both are beats. Simultaneous pitches form chords. Note times mark attacks. Prefer a short natural gesture to a chopped tail. A part can use gain, reverb, space, lowpass, highpass, duck and automation on the printed sound.
- MIDI pitch (60 = middle C). Natural registers: bass 31–52, pizz cello 43–74, pluck violin 60–81, harp 45–79, piano 45–85, marimba 41–96, flute 69–88, clarinet 53–77 and bassoon 38–67 in short articulated notes, bell 84–91. For held lines try breath 60–84 (expressive flute, about 1.7s) or cello 36–77 (bowed section, about 2.3s). Extreme shifts change the apparent size. A gate can shorten but cannot sustain them.
- Designed instruments from recordings, also MIDI. keys 45–77 warm detuned upright, pulse 31–45 deep rounded bass, bloom 53–69 swelling harmonic wash with a slow attack, bubble 48–83 exaggerated comic pitch fall. Choose for character. Test a short figure in context before extending.
- Relative semitones (0 = original) for thud (tight low drum), snap (woody backbeat), wood, log, kick, snare, shaker or a local foley- id. To play a selected fragment from an existing project asset use sample instead of voice with slice [start,contact,end] in original seconds. Tune by ear against the score. Each note resamples the take, changing speed and pitch together.
- Peak dBFS sets the level of one event before mixing. More negative is softer. Set foreground and background deliberately. Leave headroom when stacking. Check at listening level, including the quiet details. The mix can be clean yet musically empty.

## Play a surface

For a moving texture use texture instead of notes and bpm, with a foley- voice or sample and slice. Each curve point is [seconds since at, pressure 0–1, semitones, pan]. The last two default to zero. Start at zero seconds. The last point ends the print. Pressure changes fragment level and spacing. Set peak in dBFS for the whole gesture. Short grains separate fine particles, longer overlapping grains carry a sustained body. Density is fragments per second at full pressure. Keep grain × density ≤10. Listen for the original action leaking through. Try a different source if it still suggests the wrong object. Reuse the curve with a new Foley voice using replace:true.

## Review in context

Replay the approach, payoff and exit together. Can you follow the signature without looking? Does it pull attention to the right place with picture? If you suspect the lead masks the action, try a shorter articulation in the same register or recast your part with id, replace:true and voice alone. Compare the same seconds. Keep the previous voice name so you can restore it. Listen again after committing. Without audio report the timing, level and remaining uncertainty.

## Leave room to direct

When supporting lines exist, put answers, fills and doubles in separate named parts. Use minimumIntensity "balanced" on supporting parts and "full" on dispensable ornament. Leave anchors, approved parts and speech untagged. Preview a lighter arrangement with omit. Scene soundIntensity "sparse" keeps anchors, "balanced" adds support, "full" restores the whole arrangement. The editor can switch locally. Keep the chosen setting and manual mutes. Never add filler to populate a level.
