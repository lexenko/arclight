import ArclightCore

enum Guide {
    static let developTreatment = """
        For open colour, set aside the stock treatment identified in your pitch. Would you have to invent \
        a prop, time of day or light source to justify it? Keep the action and find a different pattern of \
        light, dark and saturation that makes it clear. Specify the new palette positively in generation \
        prompts. Leave the discarded palette out. Respect specified colours and references.
        Before making assets for an event, test the plan. What is the state before it happens? Which \
        layer changes and what stays fixed? If your first pitch only describes the aftermath, revise the \
        staging now. Keep any required still deliverables. Continue directly without another pitch.
        """

    static let instructions = """
        You work inside the open Arclight motion editor. Answer questions directly. For edits use project MCP, never session_search or shell discovery. Read project_decision for lasting user preferences.
        For a new scene: editor_state → guide("quickstart") (or "quickstart,motion" / "quickstart,space" / "quickstart,sound") ONCE per session → \
        if extending an existing scene or style, visually inspect it first with render_frames / style_get → \
        scene_create with ALL layers in one call → fix any critic errors reported in checks via scene_apply → \
        preview beat boundaries with render_frames (scale 0.25 for overview, focus or region for close inspection) → export only if requested. For edits: scene_get ids → scene_apply → inspect checks and cut hints → preview.
        Use asset_list for existing artwork, dimensions and usage; pass name for cutout bounds or preview:["a.png","b.png"] to compare project images directly. For batches use scene_get with scenes:["*"], detail:"tree", scene_apply edits with revisions, mix_check scenes:["*"] and render_frames shots. For tools listed under workspace_tool, request the name for its schema then supply arguments. Read scenes with scene_get (outline); use $fg/$accent/$display theme tokens. User notes live in editor_state (reply with note_resolve).
        Style memory: style_get / style_set keep illustration & look rules across chats (style_save / style_apply across projects).
        Thumbnails: thumbnail_create → thumbnail_render (feed:true) → thumbnail_apply → export {thumbnail, format:"youtube"} — see guide("thumbnails").
        For new work see guide("direction"). Follow enabled <direction> stages (brief → look → storyboard → motion feel) via ask_choice. Skip stages for direct builds. For artwork and sequence review see guide("art_direction").
        Paid AI: prefer on-device, free library, Alibaba Token Plan, or host native generation (Codex image_gen); always ask before paid fal.ai tools.
        3D spaces: box room (inside:true), furniture/props/models, light, fog, continuous camera — see guide("space").
        Sound: sound_synth (free, on-device), sound_search/sound_import (free CC), voice_generate (local free; fal paid), sound_generate and audio_transcribe (paid fal.ai). \
        You cannot hear: place by level (dB), read measurements, run mix_check after every sound edit, and see guide("sound").
        """

    static var topicNames: [String] {
        ["quickstart", "overview", "motion", "animation", "common"] + Schema.nodes.map(\.type) + [
            "project", "scene", "symbols", "effects", "ops", "export", "sound", "direction", "art_direction", "space",
            "thumbnails",
            "recipes", "patterns", "marks",
        ]
    }

    static let aliases: [String: [String]] = [
        "nodes": ["common", "text", "shape", "symbol", "image", "group"],
        "choreography": ["motion"],
        "cinematic": ["motion"],
        "3d": ["space", "box", "model", "repeater", "light", "scene"],
        "spaces": ["space"],
        "room": ["space", "box"],
        "models": ["space", "model"],
        "post": ["scene"],
        "instancer": ["repeater"],
        "repeat": ["repeater"],
        "path": ["symbols"],
        "assets": ["symbols", "image"],
        "artwork": ["symbols", "image"],
        "previews": ["thumbnails"],
        "edit": ["ops"],
        "ai": ["thumbnails"],
        "images": ["thumbnails", "image"],
        "thumbnail": ["thumbnails"],
        "preview": ["thumbnails"],
        "storyboard": ["direction"],
        "styleframes": ["direction"],
        "look": ["direction"],
        "audio": ["sound"],
        "music": ["sound"],
        "sfx": ["sound"],
        "voice": ["sound"],
        "voiceover": ["sound"],
    ]

    static func topic(_ name: String) -> String? {
        let parts = name.split(separator: ",", omittingEmptySubsequences: false).map {
            $0.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        guard !parts.isEmpty, parts.allSatisfy({ !$0.isEmpty }) else { return nil }
        if parts.count == 1 { return singleTopic(parts[0]) }
        var keys: [String] = []
        var seen = Set<String>()
        for p in parts {
            if let alias = aliases[p] {
                for k in alias where seen.insert(k).inserted { keys.append(k) }
            } else if singleTopic(p) != nil {
                if seen.insert(p).inserted { keys.append(p) }
            } else {
                return nil
            }
        }
        if seen.contains("direction") { keys.removeAll { $0 == "art_direction" } }
        return keys.compactMap(singleTopic).joined(separator: "\n\n")
    }

    private static func singleTopic(_ name: String) -> String? {
        if let a = aliases[name] { return a.compactMap(singleTopic).joined(separator: "\n\n") }
        switch name {
        case "quickstart": return quickstart
        case "overview": return overview
        case "motion": return motion
        case "animation": return animation
        case "ops": return ops
        case "export": return export
        case "sound": return sound
        case "recipes": return recipes
        case "patterns": return patterns
        case "marks": return SVGMarks.guide
        case "direction": return direction
        case "art_direction": return ArtDirection.guide
        case "space": return space
        case "thumbnails": return thumbnails
        case "common": return Schema.transformReference
        case "project":
            return """
                # Project settings
                Read project_get before changing the canvas. project_update accepts name, size:[width,height], fps, \
                soundtrack, soundTail and audioDirection. Omit fields to preserve them. A scene can override the canvas \
                with its own size (see guide("scene")). For project colours and fonts use theme_set.
                """
        case "scene": return Schema.sceneReference
        case "symbols": return symbols
        default:
            guard Schema.node(name) != nil else { return Schema.effectReference(name) }
            return Schema.reference(type: name) + (notes[name].map { "\n\n" + $0 } ?? "")
        }
    }

    static var all: String { topicNames.compactMap(singleTopic).joined(separator: "\n\n") }

    static let quickstart = """
        # Quickstart
        Canvas: 1920x1080 default, origin top-left, y points DOWN. Stay inside safe margins (x 80…1840, y 80…1000). Unknown keys fail validation.
        Anchors: text puts x at its align point (left/center/right) and y at the TOP of its capitals; rect/ellipse/box/image/symbol \
        are CENTERED on (x, y); line starts at (x, y) and uses "to":[dx,dy]; model uses center or "pivot":"bottom".
        Timing: in and out are SCENE seconds; keyframes {"k":[[t,v],[t,v,"outExpo"]]} use LAYER-LOCAL t = T - in. \
        Set explicit out on beat layers/groups before the next beat starts so titles never overlap. \
        Easings: linear, hold, spring, outExpo, outCubic, outQuart, outBack, inOutCubic. Expressions: {"expr":"clamp(t/0.6,0,1)"}.
        Tokens: $fg, $bg, $muted, $accent, $display, $body (or "$fg@25" alpha); fonts default cleanly to "Helvetica-Bold".

        ## Core layer shapes (nodes)
        text: {"id","type":"text","text":"72%","size":120,"font":"Helvetica-Bold","color":"$fg","x":960,"y":540,"align":"center","in":0,"out":2.2}
          Count-up: "text":"{v}%","value":{"k":[[0,0],[1.2,72,"outExpo"]]},"tabular":true.
          Reveal: "reveal":{"by":"word","stagger":0.08,"duration":0.4,"ease":"outExpo","from":{"opacity":0,"y":28}} (keep stagger 0.04–0.12 so words stay spaced).
        shape: "shape" is "rect" | "ellipse" | "line" | "bezier" (use "shape":"rect","radius":8 for rounded boxes).
          Rect/ellipse: {"id","type":"shape","shape":"rect","width":300,"height":16,"radius":8,"fill":"$accent","x":960,"y":540}.
          Line: {"id","type":"shape","shape":"line","x":760,"y":600,"to":[400,0],"stroke":"$accent","strokeWidth":6,"trim":[0,1]}.
          Cubic curve: use "shape":"bezier" with c1, c2 and to as [dx,dy] offsets from the start. See guide("shape").
        group: {"id","type":"group","in":0,"out":2.5} with child layers using "parent":"<groupId>".
        image / model: {"type":"image","src":"file.jpg","x":960,"y":540,"width":400,"height":300,"fit":"cover"} | \
        {"type":"model","src":"prop.glb","x":960,"y":900,"z":1200,"size":360,"pivot":"bottom"}.

        ## 3D space rules
        box room: {"id":"room","type":"box","x":960,"y":540,"z":1200,"size":[2600,1300,3000],"inside":true,"color":"#cfc8bc","shade":0.45}.
          Floor y = room.y + room.size[1]/2 (1190 above). Place standing boxes at y = surfaceY - height/2 (no sinking/floating).
          Camera {"position":[x,y,z],"target":[x,y,z],"fov":42} MUST stay inside room bounds.
          Whole-object keyframes (camera, fog, post): pass ONLY {"k":[[0,{"position":[760,500,80],"target":[960,670,1380],"fov":42}],[6,{"position":[1020,580,580],"target":[960,670,1380],"fov":42},"inOutSine"]]} — put dof inside each keyframe and NEVER mix "k" with sibling keys or nest "k" inside camera.position.
          Light pool {"type":"light","x":x,"y":surfaceY,"z":z,"pool":{"radius":240,"color":"#FFC890","intensity":2,"blend":"light"}} sits ON the lit surface.
          2D types placed in 3D need "3d":true; leave it off for crisp 2D title overlays. Keep post.grain <= 0.03 on dark 3D walls and give heroes clear light contrast.

        ## Inspect, style & motion craft
        Before changing or extending an existing scene, inspect its outline (`scene_get`) AND see how it actually looks (`render_frames`).
        Follow `<visual_style>` and the brief. Choose techniques per element and keep what needs independent motion editable. \
        See guide("direction") for look exploration, guide("symbols") for custom artwork and guide("motion") for choreography. \
        Use style_set for approved decisions and explicit project preferences.

        ## Free library, sound & verification loop
        Free 3D/textures (Poly Haven): library_search {query, kind:"model"|"texture"} → library_import {id, kind:"model"|"texture", scene?, size?} (kind MUST match!).
        Free SFX/music: sound_synth {preset, scene, at, level:-10} or sound_search → sound_import; always run mix_check {scene}.
        Updating camera/post/fog via scene_apply uses {"op":"scene","camera":...,"post":...,"fog":...} (NOT "set" on node id "post").
        Build ALL layers in one scene_create call. Fix any critic errors returned in checks immediately via scene_apply \
        (ops: add, set, key, remove, move, duplicate, shift, scene, sound). Start with render_frames across beat timestamps (scale 0.25). \
        For uncertain details inspect a 1:1 crop with time and focus (node id) or region ([x,y,w,h]). Export only if requested.
        """

    static let overview = """
        # Arclight scene format
        Units are pixels on the canvas (default 1920x1080; vertical projects are 1080x1920). Origin top-left, y down, rotation in degrees (clockwise).
        Scene: {"id","duration","background","camera","fog","post","nodes":[...]} — layers draw in list order (later = on top).
        Layer: flat JSON. Meta keys: id, type, parent (a group's id), name, in, out (scene seconds; layer-local time t starts at `in`).
        Every other key is a property — see guide(<type>) for each type's properties. Types: \(Schema.nodes.map(\.type).joined(separator: ", ")).
        Unknown or misspelled properties are rejected with a suggestion; put custom data in keys starting with "_".
        Colours: "#RRGGBB", "#RRGGBBAA", [r,g,b,a] (0-1), names, or a theme token like "$fg"; "$fg@25" is that token's colour at 25% alpha (0-100). Tokens can hold any value (fonts, numbers).
        3D layers (repeater, light, box, model, or "3d": true) render through the scene camera into a graded 3D layer; 2D layers overlay it, crisp. \
        In 3D a solid layer hides what is behind it whatever the list order; layers on one plane (a label on a panel) draw in list order.
        """

    static let animation = """
        # Animation
        Any property can be: a constant, keyframes, or an expression.
          Keyframes: {"k":[[t,value],[t,value,"ease"]]} — t in layer-local seconds. The ease on a keyframe shapes the segment ARRIVING at it.
            Numbers, arrays and colours interpolate; other values hold. Objects (e.g. the camera) interpolate field by field.
          Easings: linear, hold, spring, in/out/inOut + Sine|Quad|Cubic|Quart|Quint|Expo|Circ|Back (e.g. "outExpo"), or [x1,y1,x2,y2] bezier.
          Expression: {"expr":"JS"} — t (layer s), T (scene s), d (scene duration); in repeater "instance" also i (index) and n (count).
            Helpers: ease(name,x), clamp, lerp, smoothstep(a,b,x), rand(seed) (0-1, deterministic), noise(x), wiggle(freq,amp,seed),
            lamp(t,on) (switch-on with flicker), pick(i,n,frac,seed) (rank among exactly round(n*frac) chosen copies, or -1),
            litCount(id), instanceCount(id), litFraction(id) (live stats of a repeater, for counters).
        Good defaults: entrances 0.5-0.9 s with outExpo/outCubic, staggers 0.03-0.08 s, holds ≥ 1.5 s for reading.
        """

    static let ops = """
        scene_get {scenes:["*"],detail:"tree",section:"nodes"} also supports outline/full and sounds/meta.
        scene_apply {edits:[{scene,rev,ops}],strict:true} prevalidates all. Default saves valid scenes and reports failures.
        Retry only failed scenes with fresh revisions. Cancellation between saves leaves earlier commits intact.
        # scene_apply ops (one scene, atomic)
        {"op":"add","node":{...},"before"|"after":"id"}            insert (default on top)
        {"op":"set","id":"x" | "ids":[..], "size":140, "fill":null}  merge properties/meta; null removes
        {"op":"key","id":"x","prop":"opacity","keys":[[0,0],[0.5,1,"outCubic"]],"replace":false}  merge keyframes by time
        {"op":"remove","id"|"ids"}                                  also removes children
        {"op":"move","id":"x","before"|"after":"y" | "index":0}    reorder draw order
        {"op":"duplicate","id":"x","as":"y", ...overrides}         copies the subtree (children get "-y" suffix)
        {"op":"shift","id"|"ids","by":0.5}                           retime (in/out)
        {"op":"scene","duration":6,"background":"#111","name":"..","camera":{..},"fog":{..},"post":{..},"size":[w,h],"fps":30}  (null removes)
        Pass "rev" (from scene_get / the last result) to refuse writing over a newer edit made in the editor.
        """

    static let export = """
        # Export
        export {"scenes":["id"],"format":"mp4"|"hevc"|"prores","scale":1}
          mp4: H.264, opaque. hevc: smaller files. prores: ProRes 4444 .mov with transparency for overlaying in an NLE.
          Files go to <project>/exports/<scene>.<ext> unless out_dir is given.
        render_frames {"scene":"id","times":[0,1,2.5],"scale":0.25} returns one labelled contact-sheet image.
        Use shots:[{scene,times}] for up to 6 scenes and 12 frames. Inspect a scene at 1:1 with time and focus (node id)
        or region:[x,y,w,h] in canvas pixels. Inline images are bounded to 1280 px. Save a sheet for full detail.
        style_set stores pipeline and asset_strategy. image_generate applies promptPrefix and avoid unless use_style:false.
        Reference files must be project assets. upload_references:true requests separate permission before uploading.
        For text use maxWidth, valign and styled runs. Draw a cubic shape with shape:"bezier", c1, c2, to and trim.
        A group camera uses zoom, center and x/y pan. Set child parallax for depth. step:2 holds poses on twos.
        Try key (ink/luma), duotone, grain or boil. Use post.motionBlur {samples:4,shutter:0.5,overlay:true} for 2D.
        """

    static let sound = """
        # Sound
        You cannot hear. Work from measurements, check the mix after every edit, and let the user's ears decide taste.

        Confirm external music and narration before adding beds or voice. Save agreed audioDirection with project_update.
        Use audio_audit for cue timing and repeated endings. mix_check {scenes:["*"]} reports problems across cuts.
        For a joined export, project_update replaces soundtrack with absolute-time clips (role voice, music, ambience or sfx).
        Optional soundTail (0…10 s) extends audio across cuts and past the last frame. Check mix_check {joined:true}.
        Use audio_review only on request. Specify src or scene, start and duration up to 15 s. Each excerpt needs upload approval.
        Attribute that feedback to the audio model. Use audio_jobs for generation history and known price estimates.

        ## How a scene holds sound
        One reference track, audio (the voiceover, or music when there is no voice), and any number of sound clips, sounds, \
        each at its own time. All play in the editor and are mixed into mp4/hevc/prores exports through a limiter.
          {"op":"scene","audio":{"src":"voice.mp3","offset":0.7}}
          {"op":"sound","id":"whoosh-1","src":"whoosh.wav","offset":1.15,"gain":0.7}   adds or updates a clip
          {"op":"sound","id":"whoosh-1","remove":true}
          {"op":"scene","loudness":-14}   bring the exported mix to −14 LUFS (online video); unset = as mixed
        Clip fields: src, offset (scene s), trim (file s skipped), length (s played), gain 0…4, fadeIn, fadeOut, mute, and effects:
          pitch −24…24 semitones (length kept) · rate 0.25…4 (stretch, pitch kept) · lowpass / highpass (Hz) ·
          reverb 0…1 + space room|hall|plate|cathedral (the tail rings past the file end; length cuts it) · reverse · pan −1…1 ·
          duck N (dB the clip drops while the scene audio is speaking — music or ambience under a voice: 6–12).
          eq [low,mid,high] in dB (−18…18), width 0…2, automation [[seconds,gain],…] on the processed file before trim.
        These are real effects: never fake reverb with delayed copies or stretch by looping.

        ## The loop (every sound edit)
        1. Read the project's sound notes (shown in <sound>, or sound_notes) — what the user already liked and rejected.
        2. Know the voice: audio_analyze {scene, markers:"phrases"} for local timing and levels. Only request paid audio_transcribe after approval if word timings are needed.
        3. Get the sound; read what the tool measured (loudness, character, tone, faults) before placing it.
        4. Place it by level, not by a guessed gain: {level:-9} = 9 dB under the scene audio.
        5. mix_check {scene}: fix every problem it lists, run it again. Request image:true only for visual diagnosis.
        6. Tell the user what you measured and which timestamps to listen to. Record their reaction with sound_notes.

        ## Levels (loudest 0.4 s of each clip, against the voice's own level)
          voice: the reference. Aim the whole mix at about −14 LUFS for online video.
          effects that should be noticed: 6–12 dB under the voice. Subtle touches (ticks, small UI): 15–20 under.
          music under a voice: 12–20 dB under it (or duck 8–12). Music alone: at the voice's level.
          room tone / ambience: 20–30 under. If mix_check says "buried" or "practically silent", it adds nothing: raise or remove.
          one big moment (impact, drop) may reach the voice's level when the voice has stopped — never over it mid-sentence.
          A file's own loudness varies by 40 dB between sources: gain 0.5 means nothing until you have measured the file.

        ## Words → what to change (measure before and after)
          velvety, soft, warm, gentle, not harsh: lowpass 2000–4000, attack ≥ 20 ms (fadeIn 0.02–0.05, synth soft 0.5–0.8),
            pitch −3…−7, a little reverb (0.15–0.25 room/hall). In the report: centroid under ~1200 Hz, presence 2–5k near 0%.
          harsh, sharp, piercing, "резкий": too much 2–5 kHz or an attack under 5 ms → lowpass, soften the attack, pitch down.
          "бульк" / bloop / plop / bubble (the pleasant pop of product ads): sound_synth bloop (pure tone falling ~420→150 Hz,
            0.12–0.25 s, no noise); pitch −3…−12 for a bigger drop. Not pop (too bright and clicky), not ding.
          lower / deeper: ask — pitch or volume? Deeper = pitch −5…−12 or a tone under ~200 Hz. Under 80 Hz is felt on
            headphones and absent on phone speakers: keep some 150–400 Hz in it.
          bigger, cinematic: longer tail (reverb 0.25–0.4 hall), sub layer (synth sub), a riser or reverse before it.
          airy, light, magical: bell/chime/sparkle with highpass 300–600, long reverb, level 12–15 under.
          closer / further away: further = lowpass + more reverb + lower level; closer = dry and full range.
          too loud: lower level by 6 dB steps (3 dB is barely heard). Still "too loud" when the numbers are low → it is
            harsh, not loud: fix 2–5 kHz and the attack.

        ## Choosing and restraint
          One sound world per film: recorded with recorded, tonal sounds in the music's key (audio_analyze reports each
            file's strongest tone; use pitch to move a chime onto the key). Don't mix cartoon pops into a moody piece.
          Recorded sounds (sound_search {measure:true}, sound_generate) for anything in the foreground or realistic;
            sound_synth for motion and UI sounds and for drafts. If the user supplied a sound, use theirs.
          Sound the accents, not everything: continuous motion (drift, rotation, a slow camera) stays silent or sits on
            the bed. One riser and one big impact per film. Silence before a hit makes it; a full stop of music on the
            last word is stronger than a bang over it.
          Mood first: in a quiet, sad or tense piece effects are few, low, dark and long; in an upbeat ad they are short,
            bright and on every beat.

        ## Timing
          audio_transcribe {scene, find:"one step away"} → when a phrase is said; mark:[…] writes say-<word> markers.
          audio_analyze {scene, markers:"beats"|"bars"|"onsets"|"phrases"} → beat-N, bar-N, hit-N, line-N markers.
          A sound belongs to something seen: never before its event is on screen (not in the black before a fade-in).
          Impact, pop, bloop: start exactly on the landing frame (trim away any silence the report shows at the file start).
          Whoosh: its loudest point (about 40% in) on the fastest frame: offset = move middle − 0.4 × length.
          Riser / reverse: ends on the hit (offset = hit − length). A sound for a word starts with the word or just
            before it, not after; keep the loud part of an effect out of the middle of a sentence.

        ## Getting sounds (each can place its result: scene + at, as "sound" or "audio", with level and effects)
          sound_synth {preset, duration, pitch, soft, scene, at, level} — free, instant:
            moves: whoosh (0.6-1.2s pass-by), swipe (0.2-0.4s fast swish); swells: riser (1-4s build), reverse (1-2s cymbal);
            hits: impact (1-2s deep), boom (1.5-3s sub rumble), hit (0.2-0.4s tight thud), drop (0.4-0.8s sweep), sub (~55Hz);
            pops/UI: bloop (420→150Hz bubble), pop (0.08-0.15s), click (0.04s), tick (0.02s), blip, beep, glitch, typing;
            tonal/bells: bell, ding, chime, sparkle, success, error, pad (2-8s chord). Use soft 0.4-0.8 to tame highs.
          sound_search {query, kind:"sfx"|"music", max_seconds, measure:true} → sound_import {sound, scene, at} — free Creative
            Commons sounds and music. Credits go to assets/CREDITS.md; tell the user when one is CC BY.
          voice_generate {text, engine:"local"|"fal", voice} — voiceover; local voices are free, fal (ElevenLabs) is natural, paid.
          sound_generate {kind:"sfx"|"music", prompt, duration} — anything else, with AI (fal.ai, paid).
          asset_import {path} — a file the user gave you; it reports the same measurements.

        ## Asking
          Taste is theirs: for "which sound", "softer", "more velvety" make 2–4 candidates that differ in ways you measured
            (don't place them) and, in the editor's chat, ask with ask_choice {stage:"sound", options:[{id, title, note:"dark,
            soft attack, 9 dB under", sound:{src, scene, at, level-derived gain, replace:[ids it stands in for]}}]}.
            Elsewhere, describe the candidates and ask which.
          A word with two readings (lower, noise, longer, heavier): one line to ask before you change anything.
          sound_notes {add:"…"} after each reaction: "bloop on the food moment: wants it very low and velvety; rejected chime
            (too loud, harsh) and pop". Read them before the next sound job.
        """

    static var symbols: String {
        let all = Symbols.all()
        let packs = Dictionary(grouping: all, by: \.pack).sorted { $0.key < $1.key }
        var lines: [String] = ["# Symbols for repeater items and symbol layers ({\"symbol\":\"pack/name\"})"]
        for (pack, items) in packs {
            let names: [String] = items.map { $0.id.split(separator: "/").last.map(String.init) ?? $0.id }
            lines.append(pack + ": " + names.joined(separator: ", "))
        }
        lines.append(
            "Projects can add packs in symbols/*.json: {\"pack\":\"brand\",\"symbols\":[{\"id\":\"logo\",\"name\":\"Logo\",\"path\":\"<svg path d>\",\"rim\":\"<optional highlight path>\"}]}"
        )
        lines.append(
            "Inline paths belong in repeater items, e.g. \"items\":[{\"path\":\"M0 0 L50 100 L100 0 Z\",\"height\":100}]. These stand on the floor. For a centred 2D layer, use symbol_save then reference the result with \"type\":\"symbol\", \"symbol\":\"brand/logo\". Shape and symbol layers do not accept a path field."
        )
        lines.append("")
        lines.append("# Making your own artwork")
        lines.append(
            "symbol_save {\"pack\":\"brand\",\"id\":\"logo\",\"path\":\"<svg path d>\"} — vector shapes (logos, icons, pictograms): crisp at any size, filled with theme colours, usable as a symbol layer or in repeaters. Prefer this for flat graphics."
        )
        lines.append(
            "asset_write {\"name\":\"badge.png\",\"svg\":\"<svg …>…</svg>\",\"width\":1200} or {\"name\":\"photo.jpg\",\"base64\":\"…\"} — SVG is rasterised to PNG. Use for controlled graphics and patterns. For complex illustration follow guide(art_direction)."
        )
        lines.append(
            "For hand-built textures and parametric detail, see guide(\"marks\") for repeat formulas in inline SVG.")
        lines.append("asset_import {\"path\":\"/abs/file.png\"} copies an existing file on this Mac.")
        return lines.joined(separator: "\n")
    }

    static let notes: [String: String] = [
        "text": """
        Count-up: "text":"{v}%", "value":{"k":[[0,0],[1.5,45,"outExpo"]]}, "tabular":true.
        Entrances: the generic one (fade + slide up by word, outExpo, 0.05 s stagger) reads as auto-generated. \
        Use it rarely, never on every text, and pick a treatment for what the words do:
          Hard cut on a beat: no reveal; set "in" on the beat. Swap a word in place with two layers cut at the same time.
          Punch: "reveal":{"by":"word","stagger":0.12,"duration":0.35,"ease":"outBack","from":{"opacity":1,"scale":1.6}} \
        (no fade: the word is there at once, just too big).
          Crisp line wipe: "reveal":{"by":"line","mask":true,"duration":0.5,"ease":"outQuart","from":{"opacity":1,"y":<size>}} \
        (opacity 1, so the mask does the work and the edge stays sharp).
          Typewriter: "reveal":{"by":"char","stagger":0.045,"duration":0.01,"from":{"opacity":0}}.
          Scatter into place: "reveal":{"by":"char","order":"random","stagger":0.02,"duration":0.6,"ease":"spring",\
        "from":{"opacity":1,"x":-40,"y":30,"rotation":-25}}.
          Tracking squeeze: no reveal; key "tracking" from wide to tight (e.g. 60 → 0 over 1.2 s, outCubic) while the layer holds.
          Wipe by a shape: a moving rect as the text's "mask" {"node":"wipe"} (the mask itself is not drawn; \
        duplicate it as a visible coloured bar to lead the edge).
          Focus pull: key effects.blur 20 → 0 with opacity at 1, ideally while the camera moves.
          Pushed in: an object hits or slides past and the text reacts (key x with a spring timed to the contact).
        Mix speeds: fast arrival, slow drift afterwards (a small x or scale key over the hold) so text never \
        freezes dead. Exits matter too: key the layer out, push it off with the next element, or let the camera pass it.
        """,
        "repeater": """
        Place the repeater on the floor with x/y/z (y = floor height, larger = lower on screen) and look at it with the scene camera,
        e.g. camera {"position":[960,-50,-400],"target":[1060,830,1500]} for a floor at y=830.
        Exact share lit, in a cascade that speeds up:
          "instance":{"lit":{"expr":"var r = pick(i, n, 0.45, 7); if (r < 0) return 0; return lamp(t, 1.85 + 1.5*Math.sqrt((r+1)/Math.round(n*0.45)));"}}
        Floors, light pools, cones, contact shadows and the ambient wash are all optional looks — add only what the style needs.
        """,
    ]

    static let direction = """
        # Direction
        Start with project_get and style_get. Use the script (script_get), references and approved decisions. \
        For a new scene or a major restyle, follow only the enabled <direction> stages. Skip the stages for direct builds \
        or small edits. Reopen a settled decision only when the user asks. Make the design judgments within each stage.
        Each stage ends with ONE question. In the in-app chat, ask it with ask_choice and stop: the user answers by clicking. \
        Elsewhere, show the renders and ask in a short message, then wait for the answer. \
        Drafts are hidden from the editor's scene list on purpose: in the chat the user sees them only on the ask_choice card \
        (they can open each option large there), so never export files or make normal scenes just to show options.

        \(ArtDirection.guide)

        1. Brief (stage "brief"): Write three short paragraphs in the user’s language. Start each with a bold label for the concept, story beats and delivery specs respectively. Include mood and references, sequence, length, frame rate, layers and any actual exclusions. Keep new stylistic choices open. \
           If `<visual_style>` is set or an existing scene is referenced, inspect it with `render_frames` / `reference_analyze` BEFORE calling `ask_choice`. \
           ask_choice with no options: the user confirms it or writes what to change.
        2. Look (stage "look")
           - Pick one moment that tests the hardest visual decision in the brief. Decide what should register first and what \
        the viewer should discover next. Use framing, relative scale, spacing, contrast or timing to direct attention.
           - Match the intended finish in that moment. A sparse, abstract or deliberately rough design can be complete. \
        Preserve intentional ambiguity. Where recognition matters, retain the distinctive features at the intended viewing size.
           - Obtain the main artwork before decorating the frame. Keep a finished subject on its own layer. \
        Check newly introduced subjects just as carefully after a revision.
           - Unless the user specifies otherwise, offer 2–3 readings of the same moment. Identify what the request and \
        approved brief require every version to convey. Vary what is open. For an open style, the alternatives should read as different films \
        even as small monochrome thumbnails. Respect an established look. If only one property is in question, \
        isolate it. Describe the visible difference and its effect in one short sentence per option.
           - Use scene_create with draft:true per option. Test token changes in its scene-local theme.
           - For a film where the idea depends on motion, make a \
        short playable study of ONE change (about 2 s). Animate the action in editable layers. Generate only the \
        artwork you need for them. A camera drift over finished art cannot demonstrate a change in the subject. \
        Show the lead-in, decisive instant and consequence. Hold the result. Render these three distinct times \
        together in order. Use one render_frames call with shots across drafts where possible. Include \
        neighbours of tricky contacts on the same sheet. Extra samples are allowed. If the scene is unchanged, \
        reuse the sheet and select the three tested times for ask_choice with visual \
        {scene:"look-a",loop:true,times:[0.2,0.9,1.8]} using your actual times. In the note explain what carries \
        into the next shot. Timing choices can wait for Motion. For open alternatives that share the same \
        blocking after stripping away surface, font and palette, restage the weaker one before asking.
           - For a still request or a static design decision use visual {scene:"look-a",time:0.5}. Compare all still \
        drafts in one render_frames call with shots, one time per draft. After any repair inspect all card times again.
           - On feedback, preserve what worked and revise the disputed part. Keep tentative interpretations in the draft. \
        Use style_set for approved decisions. Use add_avoid only for explicit exclusions that apply across the project.
        3. Storyboard (stage "storyboard"): in the chosen look, 3–6 beats of the scene in order as ONE still draft ("board", 1s per beat for layout inspection only) \
           without invented interface decoration. Use concise source-backed names or quantities where helpful and allowed. Render all proposed times together with render_frames. Review the \
           entire board and fix weak beats. For repeated events, show the reset between them. For contact or \
           reversal, show the change itself. Reuse artwork and geometry from approved studies. For narration, pair each beat with its exact phrase. Check what \
           the opening suggests and what the last image resolves. When a process has a consequence beyond \
           the close-up, carry a recognisable detail into the result. In the option note link the opening action to the payoff. After any edit inspect all card times again. Use ask_choice with one option visual {scene:"board", times:[0.5, 1.5, …]}.
        4. Motion feel (stage "motion"): the hero element animating in 2–3 ways differing in timing and physics (`snappy`, `smooth`, `playful` or brief-specific). \
           Draft scenes "motion-a"… of 1.5–2 s. ask_choice with visual {scene:"motion-a", loop:true} per option.
        Then build the animated scene with scene_create. Apply agreed project tokens with theme_set where appropriate. \
        Reuse approved artwork and consult guide("motion") for choreography. Compare both sides of a cut for continuity \
        of action, framing, light and type, preserving deliberate contrasts. Verify with render_frames. For narration, \
        include the opening, key comparisons and the actual ending on the same sheet. Use recorded timing when \
        available or estimate from the script. Follow one changed detail across the cut. Check any labels against \
        the action at that instant. Fix mismatches before cleanup. Use scene_delete {drafts:true} only if all previews belong to this job.
        Keep exploration focused on the decision at hand. Limit the number of shots and duration of previews. No draft exports.
        In the in-app chat, show the whole job with update_plan before stage 1 (the stages you will ask, then the build steps: \
        assets, models, animation, check) and update it as each stage is answered, so the user always sees where they are and what is left.
        """

    static let space = """
        # Spaces: a whole scene in 3D
        For a story that happens in a place, build the place once and let the camera move through it as one continuous shot, \
        instead of separate flat frames. World units are canvas px; y points down (the floor is the largest y), z goes into the screen. \
        With no camera prop the camera looks along +z and sees the z = 0 plane 1:1 with the canvas (at 1920×1080 and fov 40 it stands at z ≈ −1484).
        1. Shell. A room is a box with "inside": true, e.g. {"type":"box","id":"room","x":960,"y":540,"z":1200,"size":[2600,1300,3000],\
        "inside":true,"color":"#cfc8bc","shade":0.45,"bottom":{"color":"#5e5040"},"top":{"color":"#e9e5dd"}}: floor y 1190, ceiling y −110, \
        back wall z 2700, near wall z −300. Keep the camera inside it (z −250…2650, y −60…1150); from outside, its near walls drop away like a dollhouse \
        (a pull-out reveal of the whole room). Faces take colours or images: library_search {kind:"texture"} for a free tiling texture \
        (library_import gives a .jpg), or image_generate a "seamless … texture, flat, even light", and set \
        {"src", "tile":[u,v]}. Or a plate: image_generate the whole place, place it as an image with "3d": true far back (big enough to fill the \
        view there), then image_depth for parallax; keep moves small (push-ins, drifts) because a relief's edges stretch. A plate also works seen \
        through a window cut in a box room (set that wall to false and build the window frame from boxes).
        2. Things in it. box for simple solids (tables, shelves, blocks: x,y,z is the centre, so a table top's y = floor − leg height). \
        model for objects and figures. First library_search {query} — free realistic CC0 models (furniture, props, plants, food, \
        tools, lamps) and textures (wood, stone, fabric for box faces) — then library_import {id, scene, x, y, z, size}. Only when nothing fits: \
        model_generate {prompt, scene, x, y, z, size, material, quality} makes one object per call (1–2 min, paid: reuse a \
        model across scenes and instance it for crowds, and get user approval before each paid fal.ai call). quality "draft" (Trellis, $0.02) for things seen small or \
        far; "standard" (Trellis 2, $0.30, clean shape and textures) for anything the camera gets close to — draft models look rough in close-ups. Describe only the object and its material; for people use faceless figures, e.g. \
        "faceless matte white mannequin sitting, hands on knees" or "faceless clay hand, palm open". pivot "bottom" with y = floor y stands it on the floor; \
        turn it with rotationY. Generated and library models are still; a model the user brings (.glb/.gltf exported with \
        animation, or a .blend through asset_import when Blender is installed) plays its own clip — a walk, a crawl, shape keys — on loop: \
        asset_import lists its clips; set clip to choose one, and give each copy a different clipOffset (and slightly different clipSpeed) so a \
        group doesn't move in step. Move the layer along its path at the pace of the cycle, or the feet slide. Flat props (posters, photos, cut-outs from image_remove_bg) are images or shapes with "3d": true, 2 px in front of their wall.
        3. Light and air. Give every box and model the same light direction (default [−0.4, −1, −0.6], from the top left front), shade 0.3–0.5 \
        for walls, 0.6–0.8 for models; clay material and a little rim for a sculpted, faceless look. fog {color: the background, near, far} adds \
        depth (near a little past the subject, far around the back wall); post bloom, grain and vignette finish it. \
        A lamp's spot is a light layer, not a painted image: it lies flat at its y, so put y on the lit surface (a table top's y = table y − half \
        its height; the floor y for a floor lamp) with x,z under the lamp, e.g. {"type":"light","id":"spot","x":960,"y":980,"z":1400,\
        "pool":{"radius":260,"color":"#FFC890","intensity":2,"blend":"light"},"beam":{"height":500,"width":220,"intensity":0.08,"color":"#FFC890"}}. \
        blend "light" (intensity 1.5–3) brightens what's under it and keeps a wood or tile texture readable; the default "add" is a glow for dark voids and washes \
        textures out. Keep the radius within the surface (past a table's edge the pool lights the floor behind it). \
        fog and post are keyframed as whole objects (like the camera), not field by field.
        4. Camera. Keyframe the whole camera object {"position","target","fov"} with eased keys (inOutSine, inOutCubic); one connected path, \
        no cuts. Push-in: position moves towards the target over 3–6 s. Pull-back reveal: the reverse, ending outside the room. Drift: move \
        position sideways with the target fixed, so near things slide past far ones. Orbit: position around the target. \
        Dolly zoom (vertigo, the world stretching while the subject stays the same size, for unease, dissociation, realisation): move the camera \
        away while narrowing fov so distance × tan(fov/2) stays constant, e.g. 700 px at fov 50 → 1650 px at fov 22. dof {focus: distance to the \
        subject, blur 6–14} isolates the subject; shake for an impact.
        5. Words. Narration and titles are 2D text layers over the 3D (crisp, no "3d"); text on a wall or object is a 3D text layer on its plane.
        Check with render_frames along the camera path: the camera never leaves the room unless that's the shot, nothing floats above the floor \
        or sinks into it, models face the camera, the subject stays framed, and text over the image stays legible.
        """

    static let patterns = """
        # Shot techniques — consult after choosing the visual idea. Adapt timing to the action and preview at the cut.
        • Match cut: carry a hero at the same normalized x/y, scale and screen velocity into the next scene. Overlap its motion by 4 frames, change only the surroundings.
        • Depth wipe: pass a near object across the lens in 8–12 frames. Cut at maximum coverage. Continue its direction on the other side, settling the distant plane last.
        • Illustrated parallax: split paper, subject, contact shadow and foreground. During a 3 s push, drift planes 1%, 3% and 7%. Keep the shadow attached and leave overscan.
        • Editorial reveal: align a short heading and image on one grid. Reveal with a moving mask over 10 frames, stagger the supporting line by 4, leave a reading hold, clear before the next beat.
        • Diagram: establish the whole, highlight one relationship at a time, trace the path before revealing the destination. Preserve the same anchors when returning to the overview.
        • Product focus: frame the silhouette in negative space. Ease the camera into a detail while a separate light sweep follows the contour, settle before the spoken keyword.
        • Vertical reframe: keep the subject on the middle third, move labels away from top and bottom UI, reflow translated text, check every language at actual delivery size.
        • Quiet bridge: carry one texture, horizon or sound bed across the cut. Start the new action on the next accent. Avoid introducing a second competing focal point.
        """

    static let recipes = """
        # Recipes
        Stat with a crowd: repeater (symbol basic/person, 45% lit via pick) + text "{v}%" whose value is
          {"expr":"Math.min(45, Math.ceil(45 * litCount('crowd') / Math.round(instanceCount('crowd') * 0.45)))"} so the number tracks the lights.
        Title card: text centred (align "center", x = width/2) with a crisp line wipe (see guide("text")) led by a line shape whose trim animates [0,0]→[0,1].
        Vertical short: project_update {"size":[1080,1920]} (or a scene override {"op":"scene","size":[1080,1920]}); keep text within x 80…1000.
        Dark backdrop behind type: rect 1920x1080 at 960,540 with a linear gradient fill from opaque top-left to transparent.
        Monologue in a room that turns strange (one shot, see guide("space")): an ordinary warm box room, a faceless clay figure across a table \
          and a clay hand in the near foreground (model_generate). Beat 1: a slow push-in over the hand while the figure "talks" (small \
          rotationY / y sways). Beat 2, as the feeling detaches: a dolly zoom over 3–4 s, the room stretching behind the figure, fog near/far \
          keyed closer, saturation down (key the whole post object, like the camera: {"k":[[4,{…}],[8,{"saturation":0.3,…}]]}), the light direction turning colder. Beat 3: everything still looks normal but the camera drifts \
          off-axis with a slight roll and dof isolates the figure. Beat 4: pull back through the near wall: the room becomes a lit box in an \
          empty dark void. Narration lines as 2D text, timed to the beats.
        """

    static let thumbnails = """
        # Thumbnails (YouTube thumbnails)
        A thumbnail page (thumbnails/<id>.json) holds artboards: still images such as the 1280x720 thumbnail, its A/B variants and a 1080x1920 Shorts cover. \
        An artboard is {"id","name","size":[w,h],"x","y","background","post","nodes":[...]}; layers are exactly the scene nodes in guide(text), guide(image) and so on, \
        rendered at t=0 (no animation needed). Size presets: \(ArtboardPresets.names.joined(separator: ", ")).
        Theme and assets are shared with the motion scenes: use tokens ($fg, $accent, $display…) and the brand stays in sync. A page can take its own tokens with \
        "theme":{"detached":true,"tokens":{...}} (tokens it lacks still come from the project); "theme":"project" links it back.
        Tools: thumbnail_list · thumbnail_create · thumbnail_get (outline; artboard + ids for full JSON) · thumbnail_apply · thumbnail_render · thumbnail_delete · \
        thumbnail_variants · template_instantiate {thumbnail} · frame_extract · reference_add · reference_analyze · image_* · history {thumbnail} · export {thumbnail, artboards, format: youtube|jpg|png}.
        thumbnail_apply ops: the scene ops (add, set, key, remove, move, duplicate, scene) on the call's "artboard" (default: the first) or an op's own "artboard"; plus \
        artboard_add {id,name,size,x,y,background,copy_from}, artboard_set {id,…}, artboard_duplicate {id,as,name}, artboard_remove {id}, artboard_move {id,index}, thumbnail {name,theme}.
        Start fast: template_list {kind:"thumbnail"} → template_instantiate {template, thumbnail, params} (layouts: face + words, before/after, big number, reaction, product, minimal); \
        image params take an asset name (empty = a placeholder silhouette to swap later with thumbnail_apply set src).
        Variants for A/B tests (YouTube Test & Compare takes up to 3): thumbnail_variants {thumbnail, artboard, variants:[{name, ops}]} or {auto:"color"|"zoom"|"background", count} — \
        change ONE thing per variant (the words, the accent colour, the crop) so the test says what worked.
        Pictures: frame_extract {video, best:3} picks the sharpest frames with the best faces (or times:[…]; or scene + times for a motion scene), and with thumbnail places one as a full-bleed background.
        References: reference_add {thumbnail, source: YouTube URL | image} keeps a thumbnail the user likes; reference_analyze {asset} returns its palette, text, faces, focus and layout notes. \
        Rebuild its structure with the user's own photos, theme and words — never copy someone else's artwork or text.
        Thumbnail rules that hold up in the feed (always check with thumbnail_render feed:true; most viewers see it about 360 px wide):
        - One focal point: a large face or object filling a third or more of the frame, cut out with a strong outline or glow if the background is busy.
        - 3–5 words at most, very heavy display font, 110 px or more on a 1280x720 artboard; never repeat the video title word for word.
        - High contrast: light text on dark or the reverse, plus one accent colour. Avoid thin strokes and small detail.
        - Keep the bottom-right corner (about 20% x 15%) free of anything important: YouTube's timestamp badge covers it.
        - Leave a margin of about 40 px; the feed rounds the corners.
        Export {thumbnail, format:"youtube"} writes JPGs under YouTube's 2 MB limit to <project>/exports/<thumbnail>_<artboard>.jpg: 1280x720 for a 16:9 artboard, \
        720x1280 for a 9:16 Shorts cover, other shapes fitted inside with their own aspect (a square at 720x720). format jpg or png keeps the artboard's own size.

        # AI pixels (image_status says what's available)
        - image_remove_bg {layer} — on-device and free: cut a person/object out of a photo, then add effects.outline for the sticker look.
        - image_select_subject {layer} — the subject's box in canvas px (place text beside it, or use it as an image_fill rect).
        - If running inside Codex, prefer your native subscription `image_gen` tool (then prefer `asset_import` by path) or Alibaba Token Plan before calling paid `fal.ai` tools. Paid `fal.ai` calls (`image_generate`, `image_fill`, `image_expand`, `image_upscale`, `image_depth`, `model_generate`, `sound_generate`, `audio_transcribe`) require user confirmation in Arclight’s native dialog.
        - `image_generate` (Alibaba Token Plan or fal.ai): no words in generated art unless requested; pass `transparent:true` for separate moving sprites/cut-outs. Pass `model` only when needed. Also available: `image_fill`, `image_expand`, `image_upscale` (paid fal.ai).
        - All take scene, or thumbnail + artboard. Results are new assets plus normal layer edits (revertible via history).

        # Layer effects (text, shape, symbol and image layers — in thumbnails and motion scenes alike)
        - "blend": "multiply" | "screen" | "overlay" | "softLight" | "add" | "color" — mixes with everything below, background included.
        - "clip": true — the layer only shows inside the layer directly below it (several clip layers in a row share that base).
        - "mask": {"node":"shapeId","mode":"alpha"|"luma","invert":false} — show the layer only where another layer is; the mask layer isn't drawn.
        - "effects": {"outline":{"color":"#FFF","width":12},"dropShadow":{"color":"#000","x":0,"y":12,"blur":24,"opacity":0.6},"glow":{"color":"$accent","radius":30,"intensity":1},"blur":0}
          Outline is the cut-out sticker look for people and objects on thumbnails; widths and blurs are in canvas px.
        - "adjust": {"brightness":0,"contrast":1,"saturation":1,"hue":0,"temperature":0}
        - Images: "fit":"cover"|"contain" with both width and height; "crop":[x,y,w,h] as fractions of the picture.
        """

    static let motion = """
        # Motion craft (not static slideshows or generic infographics)
        Choose motion that supports the brief. Preserve intentional stillness, hard cuts and graphic simplicity. \
        The techniques below are options for shots that need depth, sustained movement or a fluid transition.
        1. Separate planes so things actually move: keep background, midground props, foreground hero/subjects, shadow plates, \
           light shafts/vignettes, and animated matte masks on separate layers (use `transparent:true` cutouts or `image_remove_bg`) \
           and animate each plane at its own depth speed (parallax) and timing.
        2. Secondary motion: when a hold needs life, try slow `wiggle`/`noise`, drifting dust/light, `effects.blur` focus pulls, \
           `trim` reveals on strokes or breathing scale/rotation. Keep the primary action clear.
        3. Motivated transitions: carry an action, shape or direction across a cut. For continuous movement, bridge beats \
           with animated `mask` shapes, overlapping crossfades, directional pushes or continuous 3D camera moves.
        4. Type and data: use exact copy and consistent scales. Verify a settled reading frame. Keep labels \
           concise and respect text restrictions. When a count matters, show distinct events and the gaps between them.
        """
}
