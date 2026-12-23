# Arclight Foley

These are edited excerpts of individual [CC0 1.0](https://creativecommons.org/publicdomain/zero/1.0/) Freesound recordings. [catalog.json](catalog.json) records each source title, original creator, landing page, license, start and duration in seconds. The editor adds provenance to the project credits on import. These recordings are independent of the license on the editor code.

The source material came from the high quality MP3 previews linked by the original recording pages. Excerpts were downmixed to mono, trimmed, given short edge fades and gain adjusted for headroom, then stored in PCM WAV at 48 kHz, 16 bit. Some excerpts also have corrective filtering, documented under `processing` in the catalog. Converting the previews to PCM avoids an extra lossy encode. It cannot restore information lost in the original compression.

## Shaped recordings

Search for `motion` to find continuous gestures made from individual recordings. Each entry identifies its source in `derivedFrom` and describes the processing. Contact and event timings refer to the resulting file. The original credit and license travel with it. These textures can carry a change of energy without implying a separate literal event. Compare the movement with and without them.

## Adding a take

1. Verify the individual sound and license on the source page. Listen to the whole excerpt for other events, speech, music, clipping and distracting noise.
2. Preserve the preparation and release. Mark the perceived contact in seconds from the edited start. A sustained wash has no single contact and uses null. Describe any secondary actions honestly.
3. Use keywords for actions and plausible sources. Avoid assigning a take to a particular scene, genre or emotion. Prefer different performances over pitch variants.
4. Use a stable `foley-` id. Its suffix is the WAV basename. Preserve old ids. Run `swift test --filter FoleyTests`, listen in context and check that the preview bundle includes the recording.
