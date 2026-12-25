# Scoring · compose like a film director-composer

Think like a composer and sound architect, never an effects trigger. "This layer moved, so add a whoosh" is amateur mickey-mousing. Instead, design the whole runtime as **one dramatic, breathing musical-physical arc**: *Setup → Gather/Tension → Withhold/Vacuum → Turning Point → Afterimage*.

Build every open soundtrack on four deliberate acoustic layers (only use the ones the world earns):
1. **World / Acoustic Space** — room air, distant wind, city hum, dark sub-harmonic `drone` or `horizon` bed that places the listener *inside* the world before anything moves.
2. **Emotional Score / Harmonic Spine** — sustained, evolving harmony (`strings`, `felt`, `brass`, `organ`, `choir`, `cello`) or a bespoke track that carries the human feeling across cuts. Never omit music out of timidity when drama, atmosphere or music was asked for.
3. **Physical / Diegetic Cause** — tactile sounds that reveal material, weight, distance or an off-screen story, and ideally *cross into the score* (a scrape becoming percussion, a tick setting the tempo, a harmonic ring taking over from a physical strike).
4. **Deliberate Silence & Negative Space** — withdrawing the score (`dynamics` drop or `vacuum`) half a second before a turning point so the reveal lands with gravity.

A shape has no prescribed sound. What would you miss if it went quiet? Commit to the reading that serves this world.

## Try it

Watch the strongest passage silently. Tap the change you remember. Then tap a pulse through it. Does the action arrive on a beat, pull against it, interrupt it, or start a different rhythm? Find two or three decisive times before committing to a tempo. At 60 × beats / elapsed seconds a pulse connects two anchors. A phrase can breathe freely between anchors. Preserve a supplied track's timing.

Let something cross the boundary between score and effects. A sound of contact can establish the pulse. A change in material can take over the melody. A note may finish a scattered gesture as it becomes readable. A brief withdrawal can make a tiny detail feel enormous. In [BrightDrop](https://www.antfood.com/work/brightdrop) everyday events participate in the score. [BUCK’s iMac film](https://www.antfood.com/work/apple-imac) changes texture rapidly while the beat gives the changes a direction. Invent a relationship specific to this film.

## Compose a testable idea

Find a signature in the way the subject moves. Sing its contour with your mouth. What does it cost this performer to start, to change direction, to stop? Let that effort determine the shape, length and spacing of sounds. Cast a voice for its behaviour. Check its associations. Does a premium object become a toy, or an intimate detail a trailer?

Use sound_sketch {scene,start,duration,a:[{voice,notes},…],b:[{voice,notes},…]} for two readings of the SAME 0.5–7 seconds. Choose enough time to approach and leave the turn. Each starts at local zero and can combine 1–4 bundled parts with the notation below, including bpm or texture. No ids, at, effects, samples or project audio. Frames share an axis with interval peaks. Audio-capable chats also get A and B at matched loudness with 0.25s between them. Otherwise compare timing and dynamics only. No edit is made. Carry the winning performance into sound_phrase with at set to the scene start of this excerpt. Reassess its level against the other tracks.

For a composed passage use sound_score {scene,id,seed,mode:"preview"|"commit",clock,harmony,parts}. clock takes from/to/beats with constant bpm or a smooth accelerando/ritardando shape:"linearBPM" bpm:[start,end] (exact beat↔second mapping), or a counted accelerating roll {shape:"roll",from,to,count,spacing:[first,last]}. harmony names key, chords (i(add9), VImaj7, iv6, Vsus4), beats and voicing open/close with commonTones tie. A harmony part picks voices and range; an answer part follows source:"body.top" with delayBeats, motion:"contrary", where:"gaps", range and maxLeap; a roll part cycles pitch/pitches/pattern. preview prints timings, warnings and planHash without writing; commit writes all parts as editable sound_phrase WAVs atomically in one revision.

## Develop the idea

What should the listener expect the second time? Keep a recognizable interval, rhythm or material. Change the answer as the picture changes. Try letting a physical gesture start a theme that a player completes, or let a texture absorb the last note. When energy builds, test withholding an expected attack. Give the ending enough room to register. A loop that ignores the turn has lost the story.

Choose a foreground. Give it body, space and contrast. Let concurrent layers fuse into one cause. If another voice joins, what can it say that the first cannot? Check whether doubling every visible event makes the piece hurry. A held line can give fast cuts a single direction. Shape individual lengths and velocities like a player. When a performer returns, consider changing register, articulation or distance. Preserve the detail that made the sketch work.

## Perform

Use sound_phrase for short scored lines, repeated gestures or transforming an existing sound. No fee or network. Use sound_import for a single recording. Respect scope for music. Use an existing or authorised generated performance for sustained, expressive playing that individual notes cannot deliver.

- Supply scene and parts. One part = one named sound with id, voice, notes, optional at in scene seconds, optional dynamics curve and optional role (music, ambience or sfx). Place independent lines together. Use replace:true with the same id and full revised notes for an existing phrase. To recast it keep id, replace:true and voice alone. Read the phrase in scene_get section sounds detail full. Clip mix controls persist. Leave the reference track alone.
- Notes are [time, pitch, peak dBFS, gate, pan, attack]. Last three optional. Time starts at part at (default 0). Gate 0 plays the natural duration. Attack (seconds or beats) shapes a smooth raised-cosine crescendo swell from silence into full weight. Times, gates, attacks and dynamics times are seconds unless the part has bpm, then all are beats. Simultaneous pitches form chords. Note times mark attacks.
- Phrase-wide expression: add `dynamics: [[time, level], ...]` (2–48 points, level 0…2) for true orchestral crescendos, breathing swells (`pp → ff`) or sudden drops to silence (`subito` vacuum) right before a cut.
- **Sustained cinematic voices (arbitrary gate up to 60s, full stereo, natural release):** `strings` 36–88 (lush bowed orchestral ensemble), `brass` 28–76 (deep warm French horns / low brass swell), `drone` 24–64 (dark evolving sub-harmonic atmospheric bed), `organ` 31–88 (haunting intimate pipe organ), `choir` 45–84 (ethereal dark vocal formant pad), `felt` 28–96 (warm muted felt-hammer piano with long singing sustain). Peak dBFS is also velocity: on these voices it maps to effort 0…1 and shapes harmonic brightness, filter opening, bow air, drive and hammer attack, so −24 dBFS is darker and more intimate than −12 dBFS even level-matched. Optional `effort` (0…1) overrides it per part, `glideMs`/`legato:true` add a smooth pitch glide from the connected previous note, `seed` stabilises takes, and `translate:"small"` adds a 160–350 Hz warmth lane for tiny speakers. Seeding is per event, so inserting an earlier note never reseeds later ones. Pair with `reverb` (`0.25–0.55`) and `space` (`"hall"` or `"cathedral"`) for genuine cinematic depth.
- **Recorded MIDI instruments:** bass 31–52, pizz cello 43–74, pluck violin 60–81, harp 45–79, piano 45–85, marimba 41–96, flute 69–88, clarinet 53–77 and bassoon 38–67 in short articulated notes, bell 84–91. Held recorded takes: breath 60–84 (expressive flute, ~1.7s), cello 36–77 (bowed section, ~2.3s). Designed recorded voices: keys 45–77, pulse 31–45, bloom 53–69, bubble 48–83. Break out of the marimba/keys/pulse habit — cast instruments for the world's emotional register.
- **Relative semitones (0 = original)** for thud, snap, wood, log, kick, snare, shaker or a local foley- / motion- id. To play a selected fragment from an existing project asset use sample instead of voice with slice [start,contact,end] in original seconds. Tune by ear against the score. Each note resamples the take, changing speed and pitch together.
- **Cinematic `sound_synth` gestures:** `swell` (warm orchestral chord crescendo), `vacuum` (reverse breath & sub suction snapping to dead silence at its end — place its end on the cut), `tension` (dark bowed shimmer + low beating drone), `horizon` (vast resonant fifth & airy halo), `heartbeat` (muffled interior double pulse), `braam` (deep cinematic brass-sub resonance).
- Peak dBFS sets the level of one event before mixing. More negative is softer. Set foreground and background deliberately. Leave headroom when stacking. Check at listening level, including the quiet details. The mix can be clean yet musically empty.

## Play a surface

For a moving texture use texture instead of notes and bpm, with a foley- voice or sample and slice. Each curve point is [seconds since at, pressure 0–1, semitones, pan]. The last two default to zero. Start at zero seconds. The last point ends the print. Pressure changes fragment level and spacing; zero-pressure spans are truly silent, and `dynamics` works on texture too (seconds). Set peak in dBFS for the whole gesture. Short grains separate fine particles, longer overlapping grains carry a sustained body. Density is fragments per second at full pressure. Keep grain × density ≤10. Listen for the original action leaking through. Try a different source if it still suggests the wrong object. Reuse the curve with a new Foley voice using replace:true.

## Review in context

Replay the approach, payoff and exit together. Can you follow the signature without looking? Does it pull attention to the right place with picture? If you suspect the lead masks the action, try a shorter articulation in the same register or recast your part with id, replace:true and voice alone. Compare the same seconds. Keep the previous voice name so you can restore it. Listen again after committing. Without audio report the timing, level and remaining uncertainty.

Declare the dramatic contract as optional `arc` on `mix_check` or `review_cut`: `{music:"score"|"none", required:[{role,from,to,minActive}], turns:[{marker?,from,to,quiet:"all"|"music",depthDB}], foreground:[{id,from,to}]}`. The critic measures rendered PCM: music must be genuinely present and sustained (not missing, muted, intensity-hidden or a single click), declared turns must drop below the quiet/withholding limit including reverb returns, and sustained foreground bands below Δ −6 dB are flagged as masking risk. It returns up to three ranked actionable findings with culprit ids, measured vs expected values and a comparison window. It never mutes the project; fix the named cause and compare again. Use `music:"none"` for intentional effects-only or silent passages.

## Leave room to direct

When supporting lines exist, put answers, fills and doubles in separate named parts. Use minimumIntensity "balanced" on supporting parts and "full" on dispensable ornament. Leave anchors, approved parts and speech untagged. Preview a lighter arrangement with omit. Scene soundIntensity "sparse" keeps anchors, "balanced" adds support, "full" restores the whole arrangement. The editor can switch locally. Keep the chosen setting and manual mutes. Never add filler to populate a level.
