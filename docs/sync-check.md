# Measured sync with `mix_check`

`mix_check` accepts an optional `sync` object on the single-scene path. It checks exact expected
visual contact times against transient attacks in the **actual rendered, isolated audio** of only
the clips you name. Use it when footsteps, impacts or notes must land on frames.

```json
{
  "scene": "walk",
  "sync": {
    "times": [0.6, 1.2, 1.8, 2.4],
    "ids": ["foot-left", "foot-right"],
    "toleranceMs": 65
  }
}
```

## Schema

| field | required | bounds | meaning |
| --- | --- | --- | --- |
| `times` | yes | 1–128 strictly increasing numbers, finite, `0…scene.duration` | Exact visual contact times in scene seconds. |
| `ids` | yes | 1–32 distinct non-empty strings | Audible clip ids in that scene. Clips without an `id` use their `src` as in `mix_check` rows; the reference track id is `audio`. |
| `toleranceMs` | no | `1…500`, default `65` | Maximum absolute error for a contact to match an attack. |

Unknown fields, empty arrays, repeated ids, unsorted or duplicate times, out-of-scene times,
non-finite numbers and out-of-range tolerances are rejected with a clear message. `sync` is
unsupported with `joined`, `scenes` batches or `omit` and is rejected rather than silently ignored.
Unknown, muted, intensity-excluded, missing-file or out-of-scene clip ids are also rejected.

## What is measured

- Only the selected audible clips are rendered through the normal `SceneMix` clip path, including
  offset, trim, `length`, fades, gain, stem gain, loop placement, clip FX, rate/pitch and reverse.
  Summing only those stems gives the isolated audio; other clips and ambient beds do not take part.
- The isolated audio is searched over the relevant window around the contact series:
  `[first − max(tolerance, 0.5s), last + max(tolerance, 0.5s)]`, clipped to the scene. The 0.5 s
  context margin keeps a gross lag (for example a note 410 ms late) visible as an extra attack.
- Transient attacks are detected from 1 ms RMS frames. A candidate needs a clear rise over the
  preceding 20 ms and must reach its local peak within 40 ms, so slow swells and steady tones do not
  count. The attack time is refined to the first sample crossing the local onset threshold.
- Leading silence in a file is not an attack, and trimming into the middle of an already-sounding
  file is not treated as an attack at the clip boundary. Attacks are reported on the scene clock.

## Matching and report

Contacts and attacks are matched one-to-one inside `±toleranceMs`, maximizing the number of matches
and then minimizing total absolute error. Every contact is reported with its matched attack and
signed milliseconds where the convention is:

```text
deltaMs = (attack time − contact time) × 1000
```

Positive means the attack is **late**; negative means it is **early**. Contacts with no attack within
tolerance are listed as unmatched (with the nearest extra attack and its signed difference when one
exists). Detected attacks not matched to any contact are listed as extra attacks in the relevant
window. Unrelated clips and ambient sounds are never judged by this section.

Example output:

```text
sync: 4 contacts, 4 attacks in 0.100–2.900s · tolerance ±65 ms · isolated clips: foot-left, foot-right
  contact 0.600s → attack 0.600s: +0 ms (within tolerance)
  contact 1.200s → attack 1.230s: +30 ms (within tolerance)
  contact 1.800s → unmatched (no attack within ±65 ms)
  contact 2.400s → unmatched (no attack within ±65 ms); nearest extra attack 2.810s: +410 ms
  extra attack 2.810s (nearest contact 2.400s: +410 ms)
sync result: 2 unmatched contacts, 1 extra attack
```

When `sync` is omitted, `mix_check` keeps its existing report and behavior unchanged. Resource use
is bounded by the schema limits, a maximum relevant window span of 120 s, and the scene-length
render already performed by `mix_check`.

## Limits

Measurement finds transient attacks in the rendered isolated clips, not semantic events. A clipped
or heavily compressed continuous sound with no clear onset rise may yield no attack. Conversely, an
abrupt mid-file trim boundary can still be heard as a click by the mix report even though it is not
counted as a sync attack. Measure on the assembled scene after edits, then adjust clip placement,
trim or the sound choice and recheck.
