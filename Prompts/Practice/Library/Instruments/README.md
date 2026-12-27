# Recorded instruments

These recordings come from [Versilian Studios' VSCO 2 Community Edition](https://versilian-studios.com/vsco-community/) under [CC0](https://creativecommons.org/publicdomain/zero/1.0/). Each original take in the catalog gives the original path in the [pinned collection](https://github.com/sgossner/VSCO-2-CE/tree/440300901dfe9275fd84e0b7763af1f8443ae62e) and the start in seconds.

These are isolated performances. No themes, grooves, arrangements or audio from reference films are included. The takes are mono 48 kHz PCM16, high-passed at 32 or 60 Hz, peak matched and trimmed with a release fade. The piano is a softly played upright. Pizz, pluck and bass use pizzicato. Cello uses sustained bowing. Breath uses expressive sustained flute. The other winds use staccato. The kick is an orchestral bass drum and log is a struck log drum.

The catalog uses sounding MIDI pitches with middle C at 60. File name octaves vary by session. Zero denotes a percussion source with relative semitone control. Contact is the onset in seconds inside the edited recording. Multiple performances at a shared rounded pitch alternate on repetition.

The designed voices list their source take IDs under `derived`. Keys layers slightly detuned, delayed piano takes with soft saturation. Bloom crosses filtered forward and reversed piano tails. Pulse softens and saturates the lows of the plucked bass. Bubble bends a marimba attack down into its note. Thud shortens the orchestral drum with a falling attack and fast decay. Snap combines a sped-up snare and a delayed wood hit.

## Stereo performances

The [performance catalog](Performances/catalog.json) includes five `sound_phrase` voices from the same pinned [VSCO 2 CE collection](https://github.com/sgossner/VSCO-2-CE/tree/440300901dfe9275fd84e0b7763af1f8443ae62e). Existing voices retain their recordings. Each new take plays once. Give the next bow its own onset when you need a longer line.

| Voice | Sounding MIDI | What to listen for |
| --- | --- | --- |
| `upright` | 35–87 | A single hammer attack, then a natural stereo decay. Leave space for the strings to ring. |
| `arco` | 34–55 | A cello section. Try 36–45 for an exposed line. Higher notes work best as a quiet inner part. Shape the entrance with an attack or dynamics curve. |
| `spiccato` | 34–85 | Short bowed strokes. Repeating a pitch alternates two performances at each dynamic. |
| `violins` | 53–85 | Sustained upper strings. Give the bow time to build or swell into a phrase. |
| `horn` | 41–62 | French horn. Let a note open out before changing pitch. |

Use `[time, MIDI, peak dBFS, gate, pan, attack]` with the last three fields optional. A shorter gate brings the release forward. Peak level also controls touch. Set `effort` from 0 to 1 to choose pressure independently of level. `legato` or `glideMs` can connect nearby bowed notes. Keep overlaps short enough to hear the change of note.

The first 126 lossless stereo FLACs are 48 kHz, 16 bit. The catalog records the original relative path, trim offset in seconds, sounding root, tuning adjustment in semitones and layer. For upright and arco, preparation removes handling rumble below 0.47 times the root frequency, capped at 130 Hz, rolls off above 16 kHz, narrows excessive side energy, matches peaks and fades the edges. The cello takes also have gentle level smoothing and less high-frequency energy in the firm layer. Their 17 paired roots provide two recorded dynamics. The two `softOnly` roots use the gentler take throughout their range and open its tone with pressure.

Short bows use 15 roots with two dynamic layers and two strokes per layer. Sustained violins use nine roots and horn uses six, each with two dynamic layers. These 90 takes use a high-pass filter at 0.54 times the root frequency (up to 150 Hz), a 15.75 kHz low-pass filter, controlled stereo width, peak matching and short edge fades. The violin sustains also have light level smoothing. The catalog records each source and stroke.

## Acoustic guitars and other players

The following recordings are isolated notes published under [CC0](https://creativecommons.org/publicdomain/zero/1.0/). The catalog lists the source file, trim offset, sounding MIDI pitch, tuning correction and layer for each of the 122 takes.

| Voice | Sounding MIDI | Samples | Source |
| --- | --- | --- | --- |
| `nylon` | 40–84 | 39 roots | Roberto’s [Spanish classical guitar](https://freepats.zenvoid.org/Guitar/acoustic-guitar.html) for FreePats, 2019-06-18 bank |
| `steel` | 40–84 | 15 roots | Jeff Learman’s Martin HD28 in [Kinwie’s Discord SFZ GM bank](https://github.com/kinwie/Discord-SFZ-GM-Bank/blob/7a9c478fe331f94f246d33332f0adedb25bbbe27/Discord%20GM/Melodic/026-Acoustic%20Guitar%20%28steel%29.sfz) |
| `sax` | 44–80 | 9 roots, two dynamics | VCSL tenor saxophone, non-vibrato |
| `harmonica` | 48–96 | 13 roots | VCSL Hohner Super 64, normal sustains |
| `vibraphone` | 55–89 | 10 roots, two dynamics | VCSL vibraphone, soft mallets |
| `kalimba` | 44–79 | 17 roots | VCSL Kalimba, Tanzania |

VCSL sources are relative to the [Versilian Community Sample Library](https://github.com/sgossner/VCSL/tree/7f9e4b50cf48d03092cbcb8091c77bc67cd81409) by Versilian Studios. See the [collection license](https://github.com/sgossner/VCSL/blob/7f9e4b50cf48d03092cbcb8091c77bc67cd81409/LICENSE).

The recordings play once, without sustain loops. The two guitar voices, harmonica and kalimba use a single recorded dynamic per root. Effort changes tone at playback. Sax and vibraphone also switch recorded dynamics. A gate can damp a note early. A long gate lets it decay naturally.

Preparation uses 48 kHz, 16-bit stereo FLAC, high-pass filtering at 0.51 times the sounding frequency up to 150 Hz, a 15.75 kHz low-pass filter, peak matching and edge fades. The mono guitars and harmonica have subtle early reflections in the side channel. The other takes use controlled stereo width. Processing evens out reed pressure, shortens the lead-in on the plucked tines and softens isolated peaks on the tines and lowest mallet samples. The tuning corrections align recorded pitches to the MIDI scale.
