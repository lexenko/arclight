# Arclight Foley

These are edited excerpts of individual [CC0 1.0](https://creativecommons.org/publicdomain/zero/1.0/) Freesound recordings. [catalog.json](catalog.json) records each source title, original creator, landing page, license, start and duration in seconds. The editor adds provenance to the project credits on import. These recordings are independent of the license on the editor code.

The source material came from the high quality MP3 previews linked by the original recording pages. Excerpts were downmixed to mono, trimmed, given short edge fades and gain adjusted for headroom, then stored in PCM WAV at 48 kHz, 16 bit. Some excerpts also have corrective filtering, documented under `processing` in the catalog. Converting the previews to PCM avoids an extra lossy encode. It cannot restore information lost in the original compression.

## Shaped recordings

Search for `motion` to find continuous gestures made from individual recordings. Each entry identifies its source in `derivedFrom` and describes the processing. Contact and event timings refer to the resulting file. The original credit and license travel with it. These textures can carry a change of energy without implying a separate literal event. Compare the movement with and without them.

## Repeated contacts and moving objects

For repeated impacts, use one `sound_phrase` part per material. Write `[time, 0, peak dBFS]` for each contact. The time marks the contact itself, including when the recording has a short lead-in. A fixed seed keeps the performance repeatable and consecutive events in one part use different strokes. Leave the second column at zero to start. A shift of up to one semitone tunes the short body resonances while the attack plays at native speed.

| Voice | Recordings | Source |
| --- | --- | --- |
| `landing` | 12 padded hits | [Carpet impacts by rsellick](https://freesound.org/people/rsellick/sounds/545525/) |
| `bounce` | 6 small ball impacts | [Ball on concrete by NathanaelBray](https://freesound.org/people/NathanaelBray/sounds/650977/) |
| `knock` | 8 wooden door knocks | [Door knock series by JapanYoshiTheGamer](https://freesound.org/people/JapanYoshiTheGamer/sounds/697789/) |
| `latch` | 4 switch positions | [Fan selector by greatsoundstube](https://freesound.org/people/greatsoundstube/sounds/631536/) |

Peak dBFS controls strike force unless you set `effort` separately. Landing, bounce and knock each have a softer and a firmer set. Use bounce sparingly. A fast succession of short ball hits can turn mechanical even when the actual takes vary. Vary timing and pressure before adding another layer. Listen for a single object across the whole gesture.

For continuous movement, compare a real cloth rub or `foley-glide` with the `sound_synth` friction preset `drag`. The `rotor` preset combines a [desk fan recording](https://freesound.org/people/deleted_user_2104797/sounds/330264/) with airflow and bearing noise. It loses power three quarters of the way through the requested duration and coasts to a stop. A switch click is a separate decision.

To pull a source back, try `space: "distance"` with `reverb` near 0.2 for small changes or 0.5 for a wider view. Listen at the actual mix level. This relative perspective control darkens and narrows the direct sound, adds a brief reflection field and preserves the contact time. It has no unit of physical length.

The [contact catalog](Contacts/catalog.json) lists all eight CC0 source pages, original creators, excerpt starts in seconds and processing for the mono 48 kHz PCM banks. Frame counts and contact marks are in samples. These banks supply phrase voices and motor excitation internally. They have no separate `foley-` import IDs.

## Adding a take

1. Verify the individual sound and license on the source page. Listen to the whole excerpt for other events, speech, music, clipping and distracting noise.
2. Preserve the preparation and release. Mark the perceived contact in seconds from the edited start. A sustained wash has no single contact and uses null. Describe any secondary actions honestly.
3. Use keywords for actions and plausible sources. Avoid assigning a take to a particular scene, genre or emotion. Prefer different performances over pitch variants.
4. Use a stable `foley-` id. Its suffix is the WAV basename. Preserve old ids. Run `swift test --filter FoleyTests`, listen in context and check that the preview bundle includes the recording.
