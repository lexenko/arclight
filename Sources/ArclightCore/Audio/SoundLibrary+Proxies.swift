// Keep curated alternatives and attribution hints in catalog order.
// The search code uses that order to settle ties.
extension SoundLibrary {
    public static let soundProxyGroups: [SoundProxyGroup] = [
        SoundProxyGroup(
            terms: ["elastic", "rubber", "boing", "rebound", "bounce", "bouncing"],
            summary:
                "no exact rubber squeak or cartoon spring recording in the local library",
            proxies: [
                SoundProxy(id: "foley-strain", note: "leather tension and small crackles during compression"),
                SoundProxy(id: "foley-puff", note: "a cushioned impact with a second pat"),
                SoundProxy(id: "foley-brush", note: "a brief scuff during release"),
            ],
            offlineHint: "Try sound_phrase bounce for a single small ball impact. Fast runs can sound mechanical."),
        SoundProxyGroup(
            terms: ["rotor", "fan", "propeller", "blower", "turbine"],
            summary: "the fan recording supplies the rotor preset and has no separate import ID",
            proxies: [
                SoundProxy(id: "foley-room", note: "interior hum with traffic behind it"),
                SoundProxy(id: "foley-idle", note: "a running diesel engine with a rough pulse"),
            ],
            offlineHint: "sound_synth preset rotor uses a desk fan recording and coasts to rest in the final quarter"),
        SoundProxyGroup(
            terms: ["hinge", "pivot", "joint"],
            summary: "no isolated hinge recording in the local library",
            proxies: [
                SoundProxy(id: "foley-wind", note: "fine ratchet teeth and a final catch"),
                SoundProxy(id: "foley-detent", note: "two mechanical clicks"),
                SoundProxy(id: "foley-strain", note: "leather creaking under load"),
            ],
            offlineHint: "place a single sound_phrase latch at the stop, with sound_synth drag for the travel if needed"
        ),
        SoundProxyGroup(
            terms: ["chalk", "chalkboard", "blackboard", "slate", "squeak", "squeal"],
            summary: "no chalk, chalkboard or slate recording in the bundled local library",
            proxies: [
                SoundProxy(
                    id: "foley-pencil",
                    note: "three coarse pencil-on-paper strokes — honest proxy for a dry scratch, NOT chalk"),
                SoundProxy(
                    id: "foley-stone",
                    note: "rough stone scrape with small skips — honest proxy for grit, NOT chalk"),
                SoundProxy(
                    id: "foley-sift",
                    note: "dry granular 7 ms pencil fragments — texture only, NOT chalk"),
            ],
            offlineHint:
                "for a texture layer use sound_phrase texture on foley-pencil; real chalk needs sound_generate {purpose:\"effect\"} after dryRun preflight or a new CC0 recording"
        ),
        SoundProxyGroup(
            terms: [
                "breath", "breaths", "breathe", "breathed", "breathing", "breathless", "inhale", "inhaling", "exhale",
                "exhaling", "sigh", "sighing", "whisper", "whispering", "gasp", "gasping", "pant", "panting",
            ],
            summary:
                "no human breath, breathing, inhale, exhale, sigh, whisper or gasp recording in the bundled local library (the instrument voice 'breath' is a sustained flute, not a human breath)",
            proxies: [
                SoundProxy(
                    id: "foley-air",
                    note: "brief stick whoosh through air — air movement only, NOT breath"),
                SoundProxy(
                    id: "foley-trees",
                    note: "breeze in trees with faint birds — outdoor air bed, NOT breath"),
                SoundProxy(
                    id: "foley-glide",
                    note: "soft fabric pickup and coast — close airy motion, NOT breath"),
            ],
            offlineHint:
                "use sound_synth {preset:\"breath\"} — close unvoiced inhale and softer exhale (synthesized, not a recording); sound_phrase {voice:\"breath\"} is a recorded sustained flute (1.70 s notes); synth voices choir/drone add airy noise; no recorded human breath"
        ),
        SoundProxyGroup(
            terms: [
                "wind", "winds", "windy", "breeze", "breezes", "breezy", "air", "airy", "gust", "gusts", "gusty",
                "draft", "draught",
            ],
            summary:
                "no standalone wind, breeze or open-air ambience recording in the bundled local library; foley-trees is a gentle breeze in trees with faint birds, and foley-air is a brief close stick whoosh through air",
            proxies: [
                SoundProxy(
                    id: "foley-trees",
                    note:
                        "9.0 s gentle breeze in trees with faint high bird calls — outdoor air bed with baked birds, NOT a standalone or neutral wind"
                ),
                SoundProxy(
                    id: "foley-air",
                    note: "0.52 s close stick whoosh cutting air — brief movement, NOT wind or breeze ambience"),
            ],
            offlineHint:
                "use sound_synth {preset:\"wind\"} — open outdoor wind with drifting gusts, no birds (synthesized, not a recording); a real wind/breeze location recording needs sound_generate {purpose:\"ambience\"} after dryRun preflight or a new CC0 recording"
        ),
        SoundProxyGroup(
            terms: [
                "people", "person", "crowd", "crowds", "crowded", "chatter", "chattering", "murmur", "murmuring",
                "voice", "voices", "talk", "talking", "conversation", "babble", "audience", "spectator", "spectators",
                "laugh", "laughing", "laughter", "cheer", "cheering", "human", "humans",
            ],
            summary: "no human voice, chatter, people or crowd ambience recording in the bundled local library",
            proxies: [
                SoundProxy(
                    id: "foley-room",
                    note:
                        "9.2 s office room tone with distant traffic and low hum — background room bed, NO voices or crowd"
                ),
                SoundProxy(
                    id: "foley-stride",
                    note: "3.17 s nine uneven running footfalls and sole brushes — individual steps, NOT a crowd"),
                SoundProxy(
                    id: "foley-cloth",
                    note: "3.64 s close fabric rub with two swells — cloth handling, NOT people"),
            ],
            offlineHint:
                "no bundled crowd or voice walla; for a single spoken line use voice_generate with engine local, or make crowd ambience with sound_generate {purpose:\"ambience\"} after dryRun preflight or a new CC0 recording"
        ),
        SoundProxyGroup(
            terms: [
                "pool", "pools", "swimming", "swim", "swimmer", "swimmers", "poolside", "plunge", "dive", "diving",
                "stream", "streams", "river", "rivers", "creek", "brook", "brooks", "pond", "ponds", "lake", "lakes",
                "waterfall", "waterfalls",
            ],
            summary:
                "no swimming pool, poolside or natural stream/river/lake ambience recording in the bundled local library (foley-stream is a short pouring liquid take into a container, not an outdoor watercourse)",
            proxies: [
                SoundProxy(
                    id: "foley-surf",
                    note:
                        "8.5 s single ocean wave builds, breaks and washes back — ocean surf, NOT a pool or stream"),
                SoundProxy(
                    id: "foley-stream",
                    note:
                        "2.4 s bouncing liquid stream with distinct glugs — pouring into a container, NOT a natural stream, river or pool"
                ),
                SoundProxy(
                    id: "foley-drop",
                    note:
                        "0.34 s small water plop with rising pitch — single drop, NOT pool or stream ambience"),
                SoundProxy(
                    id: "foley-foam",
                    note:
                        "1.23 s close cluster of soft wet bubbles dispersing — wet texture, NOT pool water"),
            ],
            offlineHint:
                "for an offline synthetic water bed try sound_synth {preset:\"rain\"} (indoor rain, not a pool or stream); a real pool or stream ambience needs sound_generate {purpose:\"ambience\"} after dryRun preflight or a new CC0 recording"
        ),
        SoundProxyGroup(
            terms: ["resonant", "resonance", "bowl", "singing", "gong", "cymbal", "bowed", "bow"],
            summary:
                "no drumhead, singing bowl, gong, cymbal or bowed metal/glass in the bundled local library",
            proxies: [
                SoundProxy(
                    id: "foley-tension",
                    note:
                        "thin metallic resonance that draws tighter and releases — designed rise, NOT bowed or struck metal"
                ),
                SoundProxy(
                    id: "foley-resolve",
                    note: "soft low falling resonance bloom — designed tail, NOT a bowl or gong"),
                SoundProxy(
                    id: "foley-sheet",
                    note: "struck sheet-metal crash with a thin ringing tail — short impact, NOT a gong"),
                SoundProxy(
                    id: "foley-glass",
                    note: "small bright glass tick with a short ring — tiny, NOT a singing bowl"),
            ],
            offlineHint:
                "try sound_synth bowl for beating overtones or sound_phrase arco for sustained bowed cellos"
        ),
        SoundProxyGroup(
            terms: ["drum", "drumhead", "skin", "rim", "rimshot", "tom", "kit"],
            summary:
                "no drumhead, skin, rim or drum kit recording in the bundled local library (SoundPhrase has single-hit instruments kick, snare, wood, log, shaker, thud, snap)",
            proxies: [
                SoundProxy(
                    id: "foley-sheet",
                    note: "struck sheet-metal impact with ringing tail — metallic, NOT a drumhead"),
                SoundProxy(
                    id: "foley-clack",
                    note: "hollow wooden clack, two close attacks — wood body, NOT a drum"),
                SoundProxy(
                    id: "foley-pad",
                    note: "compact low padded tap — soft hit, NOT a drum"),
                SoundProxy(
                    id: "foley-puff",
                    note: "soft cushioned landing — soft low thud, NOT a drum"),
            ],
            offlineHint:
                "sound_phrase kick plays a recorded orchestral bass drum. Vary the level and leave space for its decay. For repeated wood contacts, try knock at pitch 0."
        ),
        SoundProxyGroup(
            terms: ["viscous", "gooey", "slimy", "thick"],
            summary:
                "limited viscous palette: wet/viscous entries are short lotion, cream, gel and soap takes (0.25–1.64 s), with no long viscous pour, stretch or loop",
            proxies: [
                SoundProxy(
                    id: "foley-flow",
                    note:
                        "thick liquid rolling under pressure with a sticky release — 1.43 s designed texture, NOT a loop"
                ),
                SoundProxy(
                    id: "foley-fold",
                    note: "viscous pull followed by sticky breaks — 1.59 s, NOT sustained"),
                SoundProxy(
                    id: "foley-squeeze",
                    note: "short gel squeeze with tiny wet pops — 0.82 s"),
                SoundProxy(
                    id: "foley-cream",
                    note: "soft thick lather spreading — 0.76 s"),
            ],
            offlineHint:
                "layer repeats with sound_phrase texture or ClipFX for length; real sustained viscous pour needs sound_generate {purpose:\"ambience\"|\"effect\"} after dryRun preflight or new recordings"
        ),
        SoundProxyGroup(
            terms: ["clockwork", "clock", "escapement", "magnetic", "geiger", "pebble", "watch", "timepiece"],
            summary:
                "no clockwork, escapement, magnetic or geiger mechanism in the bundled local library (mechanisms are single-shot miniatures; none are loop-tagged)",
            proxies: [
                SoundProxy(
                    id: "foley-wind",
                    note: "film advance ratchet train then latch — closest ratchet, NOT clockwork"),
                SoundProxy(
                    id: "foley-detent",
                    note: "two close mechanical detents — tactile click, NOT a clock"),
                SoundProxy(
                    id: "foley-switch",
                    note: "quick plastic switch, two dry ticks — dry tick, NOT clockwork"),
                SoundProxy(
                    id: "foley-catch",
                    note: "spring loads then a blunt latch snaps home — one spring snap, NOT a loop"),
            ],
            offlineHint:
                "build a ticking bed offline with sound_phrase (wood, snap, switch recordings or synth notes) or sound_synth tick/click; a real clockwork loop needs sound_generate {purpose:\"effect\"} or new recordings"
        ),
        SoundProxyGroup(
            terms: ["loop", "loopable", "looping", "seamless"],
            summary:
                "no bundled local recording is loop-tagged or seamless; ambience beds are 8.5–12 s mono takes with baked location events",
            proxies: [
                SoundProxy(
                    id: "foley-rain",
                    note: "12.0 s street rain bed — longest bed, has traffic wash and drops, NOT seamless"),
                SoundProxy(
                    id: "foley-rail",
                    note: "10.5 s approaching rail rumble — approach only, NOT loopable"),
                SoundProxy(
                    id: "foley-room",
                    note: "9.2 s office room tone with distant traffic/hum — NOT neutral, NOT seamless"),
                SoundProxy(
                    id: "foley-trees",
                    note: "9.0 s breeze with faint birds — baked bird calls, NOT neutral wind"),
            ],
            offlineHint:
                "crossfade-repeat a bed with two sound_import clips and fades, or use sound_phrase sustained synth voices/sound_synth; a true seamless loop needs sound_generate {purpose:\"ambience\"|\"score\"} or new recordings"
        ),
        SoundProxyGroup(
            terms: ["gesture", "typing", "typed", "keystroke", "keyboard"],
            summary:
                "keys and trace are bundled gesture banks exposed through sound_fit and audio_listen take, not in the local search list",
            proxies: [
                SoundProxy(
                    id: "motion-transfer",
                    note: "soft rising digital handoff — UI gesture, NOT a material stroke"),
                SoundProxy(
                    id: "motion-divide",
                    note: "fine granular digital separation — UI gesture, NOT a material stroke"),
                SoundProxy(
                    id: "motion-unfold",
                    note: "soft expanding interface pop — UI gesture, NOT a material stroke"),
                SoundProxy(
                    id: "motion-settle",
                    note: "light digital confirmation — UI gesture, NOT a material stroke"),
                SoundProxy(
                    id: "motion-pressure",
                    note: "muted low pressure and rebound — UI gesture, NOT a material stroke"),
            ],
            offlineHint: nil),
    ]
}
