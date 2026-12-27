# Arclight scene format

Generated from the schema in `Sources/ArclightCore/Schema/`. Do not edit by hand.

For a new film, use `arclight prompts story,world` or the MCP `guide` topic `story,world` before writing the script.

A colour is "#RRGGBB", "#RRGGBBAA", [r, g, b, a] (0–1), a name, a theme token such as "$fg", or a token colour at NN % alpha (0–100) such as "$fg@25".

## Common properties

| Property | Kind | Default | Description |
|---|---|---|---|
| `x` | number (px) | `0` | Horizontal position (canvas pixels, from the left). |
| `y` | number (px) | `0` | Vertical position (canvas pixels, from the top; y grows downward). |
| `z` | number (px) | `0` | Depth for 3D layers (away from the viewer). |
| `scale` | number or [x, y] | `1` | Size multiplier: 1, or [sx, sy]. |
| `rotation` | number (°) | `0` | Rotation in degrees, clockwise. |
| `rotationX` | number (°) | `0` | Tilt around the horizontal axis (3D). |
| `rotationY` | number (°) | `0` | Turn around the vertical axis (3D). |
| `anchor` | [x, y] | `[0,0]` | Pivot point for rotation and scale, in layer pixels. x,y position the anchor point, so changing anchor alone shifts the drawing; to scale a bar from its bottom edge, put y at the bottom edge and anchor at [0, h/2]. |
| `opacity` | number | `1` | 0 = invisible, 1 = solid. Multiplies down to children. |
| `visible` | bool | `true` | Hide the layer without deleting it. Not animatable. |
| `3d` | bool | `false` | Render through the scene camera into the 3D layer (inherited by children). Not animatable. |
| `parallax` | number (px) | `0` | Depth on a 2D camera group's plane: 0 moves with the camera, positive lags (farther), negative leads (nearer). |
| `step` | number | `1` | Hold each pose for N frames (2 = animate on twos). Applies to this layer and its children. Not animatable. |

## Effects for text, shape, symbol, image and group layers

| Property | Kind | Default | Description |
|---|---|---|---|
| `blend` | "normal"\|"multiply"\|"screen"\|"overlay"\|"softLight"\|"add"\|"color" | `"normal"` | In 3D, shapes and images support normal, add, screen and multiply. Other blends require 2D. Not animatable. |
| `clip` | bool | `false` | Clip to the layer below (Photoshop clipping mask): only shows where that layer is. Not animatable. |
| `mask` | {mask} |  | Show this layer only where another layer is. `false` turns it off. |
| `effects` | {effects} |  | Outline, drop shadow, glow, blur. |
| `adjust` | {adjust} |  | Brightness, contrast, saturation, hue and temperature. `false` turns it off. |
| `key` | {key} |  | Remove a background colour (ink) or key by brightness (luma). `false` turns it off. |
| `duotone` | {duotone} |  | Map brightness onto two colours. `false` turns it off. |
| `grain` | {grain} |  | Textured film grain on this layer. `false` turns it off. |
| `boil` | {boil} |  | Hand-drawn line wobble (re-traced edges). `false` turns it off. |

## `text` — Text

Type with kinetic reveals, count-ups and an optional curved baseline. For straight text, x sets alignment and y marks the top of the capitals.

| Property | Kind | Default | Description |
|---|---|---|---|
| `text` | string | `"Text"` | Text. "{v}" is replaced by value (count-ups); \n breaks lines. |
| `font` | font | `"$display"` | Font (PostScript name or a theme token like $display). |
| `size` | number (px) | `100` | Font size. |
| `color` | color | `"$fg"` | Text colour. |
| `emissive` | number | `0` | Extra linear brightness from the unshaded colour. Try 3 with bloom threshold 1. |
| `align` | "left"\|"center"\|"right" | `"left"` | Alignment around x. |
| `maxWidth` | number (px) | `0` | Wrap text at this width. Zero disables wrapping. |
| `valign` | "top"\|"middle"\|"bottom" | `"top"` | Vertical anchor for the text block. |
| `runs` | JSON |  | Inline spans [{text,font,size,bold,italic,tracking,color}]. Overrides plain text. |
| `tracking` | number (px) | `0` | Extra space between letters. |
| `lineHeight` | number | `1.1` | Line spacing as a multiple of size. |
| `uppercase` | bool | `false` | Render in capitals. |
| `value` | number | `0` | Number shown where the text has {v}; animate it for a count-up. |
| `decimals` | integer | `0` | Decimal places for {v}. |
| `thousands` | string |  | Thousands separator for {v}, e.g. " " or ",". |
| `tabular` | bool | `false` | Fixed-width digits so counters don't jitter. |
| `reveal` | {reveal} |  | Kinetic entrance (per char/word/line). |
| `textChange` | {textChange} |  | Match words or letters between text keyframes. `false` turns it off. |
| `textAccent` | {textAccent} |  | Pass emphasis across a readable line. `false` turns it off. |
| `baseline` | {baseline} |  | Live text on a cubic Bézier in local pixels. Animate offset for travel, or keyframe the whole object to reshape the curve. `false` turns it off. |

## `shape` — Shape

Rectangle, ellipse, line or cubic Bezier. Rect/ellipse are centred on x,y; a line or curve starts at x,y.

| Property | Kind | Default | Description |
|---|---|---|---|
| `shape` | "rect"\|"ellipse"\|"line"\|"bezier" | `"rect"` | Kind of shape. Not animatable. |
| `width` | number (px) | `200` | Width (rect/ellipse). |
| `height` | number (px) | `200` | Height (rect/ellipse). |
| `radius` | number (px) | `0` | Corner radius (rect). |
| `fill` | color or gradient | `"$fg"` | Fill. A colour, or a gradient: {"linear":[x0,y0,x1,y1] | "radial":[cx,cy,r], "stops":[[0,"#000"],[1,"#0000"]]} in layer pixels from the centre. |
| `emissive` | number | `0` | Extra linear brightness from the unshaded colour. Try 3 with bloom threshold 1. |
| `stroke` | color |  | Outline colour (line colour for lines). |
| `strokeWidth` | number (px) | `0` | Outline / line thickness. |
| `to` | [dx, dy] | `[200,0]` | Line end, relative to its start. |
| `trim` | [start, end] | `[0,1]` | Visible part of a line or curve, 0–1 (animate to draw on). |
| `c1` | [dx, dy] | `[50,-50]` | First Bezier control relative to start. |
| `c2` | [dx, dy] | `[150,50]` | Second Bezier control relative to start. |
| `cap` | "butt"\|"round" | `"butt"` | Line ends. |

## `symbol` — Symbol

One vector symbol from a symbol pack (the same ones repeaters use: "basic/star", "chess/knight", project/user packs), centred on x,y. Fill, opacity, transform and keyframes work like any 2D layer.

| Property | Kind | Default | Description |
|---|---|---|---|
| `symbol` | symbol id | `"basic/star"` | Symbol id "pack/name" (see symbol_list). Not animatable. |
| `size` | number (px) | `200` | Height of a full-height symbol (shorter symbols such as a pawn keep their proportion). |
| `fill` | color | `"$fg"` | Colour. |

## `image` — Image

A picture or movie from assets/, centred on x,y. Movies play at layer-local time. Set in to -1 to start one second into the movie at scene time zero. Audio is separate.

| Property | Kind | Default | Description |
|---|---|---|---|
| `src` | image file |  | File in assets/ (or an absolute path). Not animatable. |
| `width` | number (px) |  | Width (keeps aspect if height is unset). |
| `height` | number (px) |  | Height (keeps aspect if width is unset). |
| `fit` | "stretch"\|"cover"\|"contain" | `"stretch"` | With both width and height: stretch the picture, fill the box and crop (cover), or fit inside it (contain). Not animatable. |
| `crop` | [x, y, w, h] | `[0,0,1,1]` | Part of the picture to show, as fractions of it: [x, y, w, h], e.g. [0.2, 0, 0.6, 1] keeps the middle. |
| `depth` | image file |  | Depth map (white = near, see image_depth): with "3d" the picture becomes a relief that stands out towards the camera, for parallax. Not animatable. |
| `depthAmount` | number (px) | `200` | How far the nearest parts of a relief come forward. |
| `segments` | integer | `160` | Relief mesh detail along the picture's longer side. |

## `group` — Group

Moves, fades and times its children together (children set "parent"). Add blend, mask, effects or a 2D camera to composite the whole group as one layer.

| Property | Kind | Default | Description |
|---|---|---|---|
| `camera` | {camera2D} |  | 2D camera (zoom/pan) over the group's children, with parallax. `false` turns it off. |

## `repeater` — Repeater

Many copies of a symbol standing on a floor in 3D: crowds, fields of icons, charts of dots. Per-copy values via instance.

| Property | Kind | Default | Description |
|---|---|---|---|
| `layout` | "grid"\|"scatter"\|"ring"\|"points" | `"grid"` | Arrangement. Not animatable. |
| `cols` | integer | `10` | Columns (grid). |
| `rows` | integer | `10` | Rows (grid). |
| `spacing` | number or [x, z] | `100` | Distance between copies (grid). |
| `jitter` | number | `0` | Random offset as a fraction of spacing (grid). |
| `count` | integer | `100` | Number of copies (scatter, ring). |
| `area` | [w, d] | `[1000,1000]` | Area to scatter over. |
| `radius` | number (px) | `300` | Ring radius. |
| `points` | JSON |  | Explicit positions [[x,z], …] (points). |
| `seed` | number | `1` | Random seed for jitter, scatter and variant picks. |
| `items` | [{item}] |  | What each copy looks like (variants by weight). |
| `color` | color | `"$fg"` | Sprite colour. |
| `instance` | {instance} |  | Per-copy values (expressions with i, n). |
| `facing` | "camera"\|"fixed" | `"camera"` | Billboards face the camera, or keep their yaw. |
| `rim` | number | `0.8` | Edge highlight strength on lit copies. |
| `rimColor` | color | `"$fg"` | Edge highlight colour. |
| `ground` | {ground} |  | Floor. `false` turns it off. |
| `ambient` | {ambient} |  | Soft wash of light under the repeater. `false` turns it off. |
| `pool` | {pool} |  | Spotlight pool under lit copies. `false` turns it off. |
| `contact` | {contact} |  | Contact shadow under every copy. `false` turns it off. |
| `cone` | {cone} |  | Light cone above lit copies. `false` turns it off. |
| `shadow` | {shadow} |  | Silhouette shadow on the floor. `false` turns it off. |
| `beam` | {beam} |  | Soft light beam above lit copies. `false` turns it off. |

## `light` — Light

Set kind, range, target or projector to light boxes and models from x,y,z. A target implies a spot unless kind is point. Add projector for shadows, scattered light and dust. Without these properties the light draws a floor pool with an optional vertical beam. Put the pool at the floor or table surface and use pool blend "light" over a texture. Numeric settings inside projector, pool, beam and cone can be keyframed individually.

| Property | Kind | Default | Description |
|---|---|---|---|
| `kind` | "point"\|"spot" |  | Point shines in every direction. Spot follows the aim. |
| `color` | color | `"#FFFFFF"` | Colour of the 3D light and default colour of its shafts. |
| `intensity` | number | `1` | Brightness of the 3D light. |
| `range` | number (px) | `600` | Distance where the 3D light fades to zero. |
| `target` | [x, y, z] |  | Aim point in world space. Without one, spot lights and aimed shafts follow local +Z turned by rotationX and rotationY. |
| `innerAngle` | number (°) | `20` | Spot half angle where the edge fade begins. |
| `outerAngle` | number (°) | `35` | Spot half angle where the light fades to zero. |
| `projector` | {projector} |  | Cast shadows and optional volumetric light. Use spot or omit kind. `false` turns it off. |
| `pool` | {pool} |  | Floor decal. 3D emitters only draw it when explicitly set. |
| `beam` | {beam} |  | Optional soft shaft along the aim of a 3D emitter. `false` turns it off. |
| `cone` | {cone} |  | Optional widening atmospheric shaft along the aim. `false` turns it off. |

## `box` — Box

A box in 3D centred on x,y,z: furniture, blocks, or a whole room with "inside": true (you see its inner walls, floor and ceiling; from outside, the near walls drop away like a dollhouse). Each face takes a colour or an image. y points down: top is the ceiling, bottom the floor.

| Property | Kind | Default | Description |
|---|---|---|---|
| `size` | [w, h, d] | `[400,400,400]` | Width, height and depth. |
| `color` | color | `"$fg"` | Colour of every face without its own. |
| `emissive` | number | `0` | Extra linear brightness from the unshaded colour. Try 3 with bloom threshold 1. |
| `inside` | bool | `false` | Show the inner faces (a room) instead of the outer ones. Not animatable. |
| `shade` | number | `0.3` | How much faces darken away from the light (0 = flat colour). |
| `roughness` | number | `0.7` | Softness of reflections under 3D lighting. |
| `finish` | {finish} |  | Reflective finish. Try metallic 0.9 and brush 0.6 with roughness 0.3 for satin metal. `false` turns it off. |
| `light` | [x, y, z] | `[-0.4,-1,-0.6]` | Direction towards the light, in the scene (y up is negative). |
| `front` | {face} |  | Face towards the default camera (z − d/2). `false` turns it off. |
| `back` | {face} |  | Far face (z + d/2): a room's back wall. `false` turns it off. |
| `left` | {face} |  | Left face (x − w/2). `false` turns it off. |
| `right` | {face} |  | Right face (x + w/2). `false` turns it off. |
| `top` | {face} |  | Top face (y − h/2): a room's ceiling. `false` turns it off. |
| `bottom` | {face} |  | Bottom face (y + h/2): a room's floor. `false` turns it off. |

## `model` — Model

A 3D model (.glb, .gltf, .obj, .usdz, …) from assets/, centred on x,y,z and scaled so its largest side is size px. Lit and solid: it hides what's behind it. Make one with model_generate. Move, turn (rotationX, rotationY, rotation) and keyframe it like any layer. A .glb/.gltf with animation (bones, shape keys, moving parts) plays its first clip on loop by default: pick another with clip, set clipSpeed, give each copy its own clipOffset so a crowd doesn't move in step, or drive it with clipTime.

| Property | Kind | Default | Description |
|---|---|---|---|
| `src` | model file |  | Model file in assets/ (or an absolute path). Not animatable. |
| `size` | number (px) | `400` | Largest side of the model. |
| `pivot` | "center"\|"bottom" | `"center"` | Where x,y,z is: the model's centre, or the middle of its base (to stand it on a floor). Not animatable. |
| `color` | color |  | Tint: replaces plain colours, multiplies textures. |
| `emissive` | number | `0` | Extra linear brightness from the unshaded colour. Try 3 with bloom threshold 1. |
| `material` | "matte"\|"glossy"\|"clay" | `"matte"` | Surface: matte, glossy (highlight), clay (soft rim, mannequin look). Not animatable. |
| `shade` | number | `0.7` | How much the side away from the light darkens. |
| `roughness` | number |  | Softness of reflections under 3D lighting (defaults to material). |
| `rim` | number | `0` | Extra edge light, for a silhouette glow. |
| `finish` | {finish} |  | Reflective finish. Try metallic 0.9 and brush 0.6 with roughness 0.3 for satin metal. `false` turns it off. |
| `light` | [x, y, z] | `[-0.4,-1,-0.6]` | Direction towards the light, in the scene (y up is negative). |
| `clip` | string | `""` | The model's own animation to play: a clip name or number (empty: the first; "none": stand still on the first frame). Not animatable. |
| `clipSpeed` | number | `1` | Playback speed of the clip (2 = twice as fast, negative = backwards). |
| `clipOffset` | number (s) | `0` | Seconds into the clip at the layer's start: different offsets put copies out of step. |
| `clipLoop` | bool | `true` | Loop the clip; off holds its last frame. Not animatable. |
| `clipTime` | number (s) |  | Show the clip at exactly this time (keyframe it to scrub); overrides speed and offset. |

## Scene settings

| Property | Kind | Default | Description |
|---|---|---|---|
| `duration` | number (s) | `5` | Length of the scene. Not animatable. |
| `background` | color | `"$bg"` | Background colour. |
| `size` | [w, h] |  | Override the project canvas for this scene. Not animatable. |
| `fps` | number |  | Override the project frame rate. Not animatable. |
| `camera` | {camera} |  | 3D camera (keyframe the whole object to move it). |
| `fog` | {fog} |  | Distance fog for the 3D layer. |
| `ambientSky` | color |  | Ambient tint on upward-facing box and model surfaces in the 3D layer. |
| `ambientGround` | color |  | Ambient tint on downward-facing box and model surfaces in the 3D layer. |
| `post` | {post} |  | Final grade, bloom, grain, motion blur, fades. |
| `markers` | [{marker}] |  | Named times (scene_apply {"op":"marker","name":"lock","t":3.4}). Not animatable. |
| `soundIntensity` | "sparse"\|"balanced"\|"full" | `"full"` | Choose which supporting layers play. Full restores the whole arrangement. Independent of mute and gain. Not animatable. |
| `stemMix` | JSON |  | Persistent per-stem mix trims keyed by role (music, ambience, sfx, voice): {gain: 0…4, mute: bool}. Not animatable. |
| `room` | {room} |  | Shared stereo room bus so multiple instruments and foley sit inside one coherent physical space. Not animatable. |
| `audio` | {audio} |  | Reference audio track. Not animatable. |
| `loudness` | number (LUFS) |  | Bring the exported mix to this loudness (−14 suits online video). Unset: levels stay as mixed. Not animatable. |
| `sounds` | [{sound}] |  | Sound clips over the audio (scene_apply {"op":"sound","id":"pop-1","src":"pop.wav","offset":1.2}). Not animatable. |

### `camera` object

Perspective camera for 3D layers. Without one, 3D layers line up 1:1 with the 2D canvas.

| Property | Kind | Default | Description |
|---|---|---|---|
| `position` | [x, y, z] |  | Where the camera is. |
| `target` | [x, y, z] |  | What it looks at. |
| `fov` | number (°) | `40` | Vertical field of view. |
| `roll` | number (°) | `0` | Tilt of the horizon. |
| `dof` | {dof} |  | Depth of field. |
| `shake` | [{shake}] |  | Jolts; keep the same list in every camera keyframe. |
| `near` | number | `1` | Near clip distance. |
| `far` | number | `100000` | Far clip distance. |

### `dof` object

Depth of field.

| Property | Kind | Default | Description |
|---|---|---|---|
| `focus` | number (px) |  | Distance in focus (default: camera→target). |
| `blur` | number (px) | `0` | Maximum blur radius. |
| `range` | number | `0.5` | Fraction of the focus distance to reach full blur. |

### `shake` object

A decaying camera jolt (e.g. on a beat).

| Property | Kind | Default | Description |
|---|---|---|---|
| `at` | number (s) |  | Scene time of the jolt. |
| `y` | number (px) | `8` | Vertical amplitude. |
| `roll` | number (°) | `0.35` | Roll amplitude. |
| `decay` | number | `9` | How fast it settles (per second). |
| `freq` | number (Hz) | `9` | Shake frequency. |
| `duration` | number (s) | `0.6` | Length of the jolt. |

### `fog` object

Fades 3D layers into a colour with distance.

| Property | Kind | Default | Description |
|---|---|---|---|
| `color` | color | `"$bg"` | Fog colour (default: background). |
| `near` | number (px) | `1000` | Distance where fog starts. |
| `far` | number (px) | `5000` | Distance of full fog without density. |
| `density` | number |  | Exponential fog per px past near. Replaces far. |
| `heightFalloff` | number | `0` | Fog thins exponentially per px above horizonY. |
| `horizonY` | number (px) | `0` | World y where fog reaches full density. |

### `post` object

Final grade. Applies to the 3D layer and background; 2D layers stay crisp unless gradeOverlay.

| Property | Kind | Default | Description |
|---|---|---|---|
| `exposure` | number (stops) | `0` | Brightness in stops. |
| `contrast` | number | `1` | 1 = unchanged. |
| `saturation` | number | `1` | 0 = black and white, 1 = unchanged. |
| `temperature` | number | `0` | Cool (−1) to warm (+1). |
| `shadowTint` | color |  | Subtle shadow tint. Reduce alpha to weaken it. |
| `highlightTint` | color |  | Subtle highlight tint. Reduce alpha to weaken it. |
| `tonemap` | bool | `false` | Filmic highlight roll-off. |
| `vignette` | number or {vignette} | `0` | Darkened corners: amount, or {amount, softness}. |
| `grain` | number | `0` | Film grain (over everything). |
| `bloom` | number or {bloom} | `0` | Glow intensity, or {intensity, threshold, levels, halation}. |
| `motionBlur` | number or {motionBlur} | `1` | Sub-frame motion blur: samples, or {samples, shutter}. |
| `fade` | {fade} |  | Fade in/out. |
| `gradeOverlay` | bool | `false` | Also grade 2D layers. |

### `vignette` object

Darkened corners.

| Property | Kind | Default | Description |
|---|---|---|---|
| `amount` | number | `0.6` | Strength. |
| `softness` | number | `0.6` | Width of the falloff. |

### `bloom` object

Glow around bright areas (light pools, flashes).

| Property | Kind | Default | Description |
|---|---|---|---|
| `intensity` | number | `0.5` | Glow strength. |
| `threshold` | number | `1` | Linear brightness threshold. Use 1 to isolate HDR practicals in emissive scenes. |
| `halation` | number | `0` | Warm red-orange scatter on wide bloom levels. |
| `levels` | integer | `5` | Glow size. |

### `motionBlur` object

Average sub-frames in full-quality renders. Enable overlay for 2D motion.

| Property | Kind | Default | Description |
|---|---|---|---|
| `overlay` | bool | `false` | Include 2D layers in sub-frame sampling. |
| `samples` | integer | `1` | Sub-frames per frame. |
| `shutter` | number | `0.5` | Shutter as a fraction of a frame (0.5 = 180°). |

### `fade` object

Fade from/to a colour at the start/end of the scene.

| Property | Kind | Default | Description |
|---|---|---|---|
| `in` | number (s) | `0` | Fade-in length. |
| `out` | number (s) | `0` | Fade-out length. |
| `color` | color | `"$bg"` | Fade colour (default: background). |

### `marker` object

A named time; snap to it, and use marker("name") in expressions.

| Property | Kind | Default | Description |
|---|---|---|---|
| `name` | string |  | Unique name, e.g. "lock" or "beat-3". |
| `t` | number (s) |  | Scene time. |
| `color` | color |  | Colour on the ruler. |

### `room` object

Shared stereo room space bus applied across post-stem-gain stems so instruments share one room.

| Property | Kind | Default | Description |
|---|---|---|---|
| `preset` | "intimate"\|"room"\|"chamber"\|"hall"\|"cathedral"\|"exterior" | `"room"` | Acoustic space preset: intimate, room, chamber, hall, cathedral or exterior. |
| `mix` | number |  | Overall wet return level (0…1). Uses the preset default when omitted. |
| `size` | number |  | Room scale and tail length (0…1). Uses the preset default when omitted. |
| `damping` | number |  | High-frequency wall absorption (0 bright, 1 warm/dark). Uses the preset default when omitted. |
| `width` | number |  | Stereo spread of the room return (0 mono, 1 full stereo). Uses the preset default when omitted. |

### `audio` object

Reference audio (voiceover, music): plays with the scene and is mixed into exports.

| Property | Kind | Default | Description |
|---|---|---|---|
| `src` | audio file |  | File in assets/ (wav, aiff, mp3, m4a). |
| `offset` | number (s) | `0` | Scene time where the audio starts. |
| `trim` | number (s) | `0` | Seconds skipped at the start of the file. |
| `gain` | number | `1` | Volume multiplier. |
| `fadeIn` | number (s) | `0` | Fade-in length. |
| `fadeOut` | number (s) | `0` | Fade-out where the audio stops (its end or the scene end). |
| `length` | number (s) |  | Seconds played from trim (default: the rest of the file). |
| `pitch` | number (st) | `0` | Pitch shift in semitones (−12 = an octave lower); the length stays the same. |
| `rate` | number | `1` | Speed without changing pitch (0.5 = twice as long). trim and length count in the stretched sound. |
| `lowpass` | number (Hz) |  | Remove everything above this: softer, darker, further away. |
| `highpass` | number (Hz) |  | Remove everything below this: thinner, leaves room for voice and bass. |
| `reverb` | number | `0` | Reverb amount (0.15–0.35 is plenty); the tail rings past the end. |
| `space` | string | `"hall"` | Reverb space: room, hall, plate or cathedral. |
| `reverse` | bool | `false` | Play backwards. |
| `pan` | number | `0` | Stereo position: −1 left, 1 right. |
| `duck` | number (dB) | `0` | Lower this clip by so much while the scene audio is speaking (music under a voice: 6–12). |
| `role` | "voice"\|"music"\|"ambience"\|"sfx" |  | Audio stem role. |
| `eq` | [low, mid, high] |  | Three band gain, −18 to +18 dB. |
| `width` | number | `1` | Stereo width, 0 mono, 1 original. |
| `automation` | JSON |  | Gain envelope [[clip seconds, multiplier 0…4], …], strictly increasing times. |
| `send` | number |  | Shared room send (0…1). Defaults to 0.25 for voice, including untagged reference audio, and 1 for other roles. |
| `loop` | bool | `false` | Seamlessly loop the clip with an equal-power crossfade to fill its length or the scene. |
| `loopFade` | number (s) | `0.35` | Equal-power cos/sin crossfade duration at each loop boundary. |
| `mute` | bool | `false` | Leave out of exports. |

### `sound` object

A sound clip (whoosh, pop, stinger, extra voice line) mixed over the reference audio at its own time.

| Property | Kind | Default | Description |
|---|---|---|---|
| `id` | string |  | Unique name, e.g. "whoosh-1". |
| `minimumIntensity` | "sparse"\|"balanced"\|"full" | `"sparse"` | Sparse for essential parts, balanced for support, full for optional details. Speech always plays unless muted. |
| `src` | audio file |  | File in assets/ (wav, aiff, mp3, m4a). |
| `offset` | number (s) | `0` | Scene time where the audio starts. |
| `trim` | number (s) | `0` | Seconds skipped at the start of the file. |
| `gain` | number | `1` | Volume multiplier. |
| `fadeIn` | number (s) | `0` | Fade-in length. |
| `fadeOut` | number (s) | `0` | Fade-out where the audio stops (its end or the scene end). |
| `length` | number (s) |  | Seconds played from trim (default: the rest of the file). |
| `pitch` | number (st) | `0` | Pitch shift in semitones (−12 = an octave lower); the length stays the same. |
| `rate` | number | `1` | Speed without changing pitch (0.5 = twice as long). trim and length count in the stretched sound. |
| `lowpass` | number (Hz) |  | Remove everything above this: softer, darker, further away. |
| `highpass` | number (Hz) |  | Remove everything below this: thinner, leaves room for voice and bass. |
| `reverb` | number | `0` | Reverb amount (0.15–0.35 is plenty); the tail rings past the end. |
| `space` | string | `"hall"` | Reverb space: room, hall, plate or cathedral. |
| `reverse` | bool | `false` | Play backwards. |
| `pan` | number | `0` | Stereo position: −1 left, 1 right. |
| `duck` | number (dB) | `0` | Lower this clip by so much while the scene audio is speaking (music under a voice: 6–12). |
| `role` | "voice"\|"music"\|"ambience"\|"sfx" |  | Audio stem role. |
| `eq` | [low, mid, high] |  | Three band gain, −18 to +18 dB. |
| `width` | number | `1` | Stereo width, 0 mono, 1 original. |
| `automation` | JSON |  | Gain envelope [[clip seconds, multiplier 0…4], …], strictly increasing times. |
| `send` | number |  | Shared room send (0…1). Defaults to 0.25 for voice, including untagged reference audio, and 1 for other roles. |
| `loop` | bool | `false` | Seamlessly loop the clip with an equal-power crossfade to fill its length or the scene. |
| `loopFade` | number (s) | `0.35` | Equal-power cos/sin crossfade duration at each loop boundary. |
| `mute` | bool | `false` | Leave out of exports. |

### `reveal` object

Kinetic entrance: animates characters, words or lines one after another.

| Property | Kind | Default | Description |
|---|---|---|---|
| `by` | "char"\|"word"\|"line" | `"char"` | Unit that animates. |
| `stagger` | number (s) | `0.04` | Delay between units. |
| `duration` | number (s) | `0.6` | Duration of each unit's animation. |
| `delay` | number (s) | `0` | Wait before the first unit starts (layer time). |
| `ease` | easing | `"outExpo"` | Easing curve. |
| `from` | {from} |  | Start state of each unit. |
| `mask` | bool | `false` | Clip each line to its own box (slide up from behind a line). |
| `order` | "forward"\|"reverse"\|"center"\|"random" | `"forward"` | Order in which units start. |

### `from` object

Where each unit starts before animating to its rest state.

| Property | Kind | Default | Description |
|---|---|---|---|
| `opacity` | number | `0` | Starting opacity. |
| `x` | number (px) | `0` | Starting horizontal offset. |
| `y` | number (px) | `40` | Starting vertical offset (positive = from below). |
| `scale` | number | `1` | Starting scale. |
| `rotation` | number (°) | `0` | Starting rotation. |
| `skew` | number (°) | `0` | Starting slant, easing to upright. |

### `textChange` object

Keep shared type visible between consecutive plain text keys. Ends on the new key.

| Property | Kind | Default | Description |
|---|---|---|---|
| `by` | "word"\|"char" | `"word"` | Match whole words or individual glyphs. |
| `duration` | number (s) | `0.45` | Transition into each new text key. |
| `style` | "slide"\|"fade" | `"slide"` | How the changed text enters and leaves. |

### `textAccent` object

Emphasize existing type in place, then return it to rest.

| Property | Kind | Default | Description |
|---|---|---|---|
| `by` | "word"\|"char"\|"line" | `"word"` | Unit to emphasize. |
| `start` | number (s) | `0` | Start in layer time. |
| `duration` | number (s) | `1` | Time across the entire title. |
| `rise` | number | `0.1` | Lift as a fraction of cap height. Use zero for color alone. |
| `color` | color |  | Optional highlight color. `false` turns it off. |

### `baseline` object

Align left, center or right at the start, halfway point or end by distance. The first baseline follows the curve by default. Use valign middle or bottom to place that part of the block on the curve. Allow wide turns for tall letters.

| Property | Kind | Default | Description |
|---|---|---|---|
| `from` | [x, y] | `[0,0]` | Start relative to the layer. |
| `c1` | [x, y] |  | First control in layer pixels. Defaults to one third along the straight line. |
| `c2` | [x, y] |  | Second control in layer pixels. Defaults to two thirds along the straight line. |
| `to` | [x, y] | `[600,0]` | End relative to the layer. |
| `offset` | number (px) | `0` | Signed distance along the curve. Text continues straight past either end. |
| `bend` | bool | `true` | Bend the strokes with the curve. Set false to rotate each rigid glyph along its tangent. |

### `camera2D` object

A 2D camera over the group's children: zoom and pan, with per-child parallax.

| Property | Kind | Default | Description |
|---|---|---|---|
| `zoom` | number | `1` | Magnification of the focal plane. |
| `x` | number (px) | `0` | Horizontal pan. |
| `y` | number (px) | `0` | Vertical pan. |
| `center` | [x, y] | `[0,0]` | Zoom pivot in the group's pixels. |
| `distance` | number (px) | `1000` | Parallax strength: larger = weaker depth effect. |

### `item` object

One kind of sprite in a repeater. Variants are picked randomly by weight.

| Property | Kind | Default | Description |
|---|---|---|---|
| `symbol` | symbol id |  | Vector symbol, e.g. "basic/person", "chess/knight", or one from a project/user pack. |
| `height` | number (px) | `100` | Height in world pixels. |
| `weight` | number | `1` | How often this variant appears relative to the others. |
| `widthScale` | number | `1` | Narrow (<1) or widen (>1) the silhouette. |
| `rim` | bool | `true` | Set false to drop the symbol's edge highlight. Not animatable. |
| `rimWidth` | number | `0.025` | Highlight stroke width as a fraction of height. |
| `path` | string |  | Custom SVG path data instead of a symbol (bottom stands on the floor). |
| `fillRule` | "nonzero"\|"evenodd" | `"nonzero"` | Fill rule for a custom path. |
| `glyph` | string |  | A text character or emoji instead of a symbol. |
| `font` | font |  | Font for a glyph. |
| `src` | image file |  | An image file instead of a symbol. |
| `shape` | "ellipse"\|"rect" |  | A plain shape instead of a symbol. |
| `width` | number (px) |  | Width of a plain shape. |
| `piece` | "pawn"\|"rook"\|"knight"\|"bishop"\|"queen"\|"king" |  | Legacy alias for symbol "chess/<piece>". |

### `instance` object

Per-copy values. Use expressions with i (index) and n (count) to vary each copy.

| Property | Kind | Default | Description |
|---|---|---|---|
| `x` | number (px) |  | Offset along the floor's x. |
| `y` | number (px) |  | Offset up/down (negative = up). |
| `z` | number (px) |  | Offset along the floor's depth. |
| `scale` | number |  | Size multiplier. |
| `opacity` | number |  | Opacity multiplier. |
| `lit` | number |  | 0 = dark, 1 = lit (pools, cones, rim light), >1 = flash. |
| `variant` | integer |  | Index into items (overrides the random pick). |
| `color` | color |  | Tint for this copy. |
| `yaw` | number (°) |  | Turn for facing "fixed". |
| `rotation` | number (°) |  | Same as yaw. |
| `visible` | bool |  | Hide this copy. |

### `ground` object

Floor plane under a repeater.

| Property | Kind | Default | Description |
|---|---|---|---|
| `color` | color | `"#0B0B0B"` | Floor colour. |
| `size` | [w, d] |  | Floor size (default: fits the layout). |
| `checker` | {checker} |  | Optional checkerboard. `false` turns it off. |

### `checker` object

Checkerboard on the floor, cells centred on grid positions.

| Property | Kind | Default | Description |
|---|---|---|---|
| `size` | number (px) |  | Cell size (default: grid spacing). |
| `color` | color | `"$fg"` | Colour of the lighter cells. |
| `opacity` | number | `0.045` | Strength of the lighter cells. |

### `ambient` object

Soft wash of light under the whole repeater, growing as more copies are lit.

| Property | Kind | Default | Description |
|---|---|---|---|
| `intensity` | number | `0.035` | Base brightness. |
| `grow` | number | `0.07` | Extra brightness × fraction lit. |
| `radius` | number (px) |  | Size of the wash (default: fits the layout). |
| `color` | color | `"$fg"` | Light colour. |
| `center` | [x, z] |  | Centre on the floor (default: layout centre). |

### `pool` object

Spotlight pool on the floor under each lit copy (additive, blooms).

| Property | Kind | Default | Description |
|---|---|---|---|
| `radius` | number (px) | `44` | Pool radius. |
| `color` | color | `"#FFFFFF"` | Light colour. |
| `intensity` | number | `1.2` | Brightness (above 1 glows with bloom). |
| `softness` | number | `0.5` | Edge softness (0 = hard disc, 1 = all falloff). |
| `falloff` | number | `1` | How quickly it fades from the centre. |
| `spill` | {spill} |  | Optional wide glow. `false` turns it off. |
| `blend` | "add"\|"light" | `"add"` | add: glow added on top (shows on a dark void, washes out textures); light: brightens the surface under it (a box table or floor), keeping its texture. |

### `spill` object

Wide faint glow around each pool that lifts neighbouring silhouettes.

| Property | Kind | Default | Description |
|---|---|---|---|
| `radius` | number | `3` | Size as a multiple of the pool radius. |
| `intensity` | number | `0.16` | Brightness. |

### `contact` object

Dark disc under every copy, as if lit from straight above.

| Property | Kind | Default | Description |
|---|---|---|---|
| `radius` | number | `0.17` | Radius as a fraction of item height. |
| `opacity` | number | `0.85` | Darkness. |
| `softness` | number | `0.3` | Edge softness. |

### `cone` object

Light cone from a lamp above each lit copy down to its pool.

| Property | Kind | Default | Description |
|---|---|---|---|
| `height` | number | `5.4` | Lamp height as a multiple of item height. |
| `radius` | number (px) |  | Cone base radius (default: pool radius). |
| `intensity` | number | `1` | Brightness. |
| `color` | color | `"$fg"` | Light colour. |

### `shadow` object

Silhouette laid on the floor, pointing away from the light.

| Property | Kind | Default | Description |
|---|---|---|---|
| `opacity` | number | `0.6` | Darkness. |
| `length` | number | `1` | Length as a multiple of item height. |
| `angle` | number (°) | `0` | Direction on the floor (0 = away from camera). |
| `litOnly` | bool | `true` | Only lit copies cast shadows. |

### `beam` object

Soft billboard light beam above each lit copy (lighter than cone).

| Property | Kind | Default | Description |
|---|---|---|---|
| `height` | number (px) | `900` | Beam height. |
| `width` | number (px) | `160` | Beam width. |
| `intensity` | number | `0.12` | Brightness. |
| `color` | color | `"#FFFFFF"` | Light colour. |

### `projector` object

Projected spotlight with contact-hardening shadows. Models, boxes and opaque parts of 3D cards cast onto boxes and models. Use a target and enough range to reach the receiver.

| Property | Kind | Default | Description |
|---|---|---|---|
| `width` | number (px) |  | Source width in world pixels. Wider sources soften distant shadows and broaden reflections. Defaults to 2% of range. |
| `height` | number (px) |  | Source height, defaulting to width. Try a tall narrow strip on metal. Rotation turns the source. |
| `shadow` | number | `1` | Strength of the cast shadows. |
| `haze` | number | `0` | Light scattered in air, cut by the same silhouettes. Start near 0.2 instead of layering a beam. |
| `dust` | number | `0` | Fine moving motes visible only in the projected light. Wind carries them. |
| `turbulence` | number | `0.4` | Variation in haze density. Set to zero for still air. |
| `scale` | number (px) | `180` | Size of the eddies in world pixels. |
| `wind` | [x, y, z] | `[12,-7,3]` | Haze drift in world space. Negative y rises. |

### `finish` object

Studio surface under 3D lights. Set the layer's roughness for highlight width, then use a projector to reflect the shape of a light.

| Property | Kind | Default | Description |
|---|---|---|---|
| `metallic` | number | `0` | From dielectric to metal tinted by the surface colour. |
| `coat` | number | `0` | Clear glossy layer above the base material. |
| `brush` | number | `0` | Directional polishing. Positive follows local X, negative follows local Y. |
| `circular` | bool | `false` | Turn the grain and brushing into concentric rings around local Z. Use on a centred dial with brush 0.8 and grain 0.3. |
| `grain` | number | `0` | Fine surface relief fixed to the object. |
| `scale` | number (px) | `3` | Grain spacing in local pixels, after fitting a model to size. |
| `contact` | number (px) | `0` | Contact shading radius in world pixels. Try 60 on a tabletop to pick up shadow and reflected colour from nearby visible objects. |

### `face` object

One face of a box.

| Property | Kind | Default | Description |
|---|---|---|---|
| `color` | color |  | Colour (tints the image when there is one). |
| `emissive` | number |  | Override the box's emissive value for this face. |
| `src` | image file |  | Image stretched over the face (or tiled with tile). Not animatable. |
| `tile` | [u, v] | `[1,1]` | How many times the image repeats across the face. |

### `mask` object

Another layer used as this layer's mask; the mask layer itself is not drawn.

| Property | Kind | Default | Description |
|---|---|---|---|
| `node` | string |  | Id of the mask layer. Not animatable. |
| `mode` | "alpha"\|"luma" | `"alpha"` | Use the mask's opacity, or its brightness. Not animatable. |
| `invert` | bool | `false` | Show the layer where the mask is NOT. Not animatable. |

### `effects` object

Layer effects, drawn under the layer (blur applies to the layer itself).

| Property | Kind | Default | Description |
|---|---|---|---|
| `outline` | {outline} |  | Outer stroke. `false` turns it off. |
| `dropShadow` | {dropShadow} |  | Drop shadow. `false` turns it off. |
| `glow` | {glow} |  | Outer glow. `false` turns it off. |
| `blur` | number (px) | `0` | Gaussian blur of the layer. |

### `outline` object

Stroke around the layer's outer edge — the cut-out 'sticker' look of thumbnails.

| Property | Kind | Default | Description |
|---|---|---|---|
| `color` | color | `"#FFFFFF"` | Outline colour. |
| `width` | number (px) | `12` | Thickness. |
| `opacity` | number | `1` | Opacity. |

### `dropShadow` object

Soft shadow behind the layer.

| Property | Kind | Default | Description |
|---|---|---|---|
| `color` | color | `"#000000"` | Shadow colour. |
| `x` | number (px) | `0` | Horizontal offset. |
| `y` | number (px) | `12` | Vertical offset. |
| `blur` | number (px) | `24` | Softness. |
| `opacity` | number | `0.6` | Opacity. |

### `glow` object

Coloured light around the layer.

| Property | Kind | Default | Description |
|---|---|---|---|
| `color` | color | `"$accent"` | Glow colour. |
| `radius` | number (px) | `30` | Size. |
| `intensity` | number | `1` | Strength. |

### `adjust` object

Colour adjustments for this layer only.

| Property | Kind | Default | Description |
|---|---|---|---|
| `brightness` | number | `0` | Lighter / darker. |
| `contrast` | number | `1` | 1 = unchanged. |
| `saturation` | number | `1` | 0 = grey, 1 = unchanged. |
| `hue` | number (°) | `0` | Hue rotation. |
| `temperature` | number | `0` | Cooler (−) / warmer (+). |

### `key` object

Key out a colour or a brightness range.

| Property | Kind | Default | Description |
|---|---|---|---|
| `mode` | "ink"\|"luma" | `"ink"` | ink: remove the key colour (paper) leaving the ink. luma: keep the bright areas. Not animatable. |
| `color` | color | `"#FFFFFF"` | Key colour for ink (the paper to remove). |
| `tolerance` | number | `0.1` | Ink: how close to the key colour still gets removed. Luma: brightness threshold. |
| `softness` | number | `0.1` | Edge softness of the key. |
| `invert` | bool | `false` | Keep what would be removed. Not animatable. |

### `duotone` object

Two-colour ramp by brightness.

| Property | Kind | Default | Description |
|---|---|---|---|
| `shadows` | color | `"#000000"` | Colour for dark areas. |
| `highlights` | color | `"#FFFFFF"` | Colour for bright areas. |

### `grain` object

Clumped film grain (reads as stock, not per-pixel static).

| Property | Kind | Default | Description |
|---|---|---|---|
| `amount` | number | `0.1` | Grain strength. |
| `size` | number (px) | `2` | Grain clump size. |
| `rate` | number (fps) | `12` | How often the grain re-rolls (0 = static). |

### `boil` object

Hand-drawn wobble: edges re-roll on a stepped clock like re-traced animation.

| Property | Kind | Default | Description |
|---|---|---|---|
| `amount` | number (px) | `1.5` | Wobble amplitude. |
| `rate` | number (fps) | `8` | How often the wobble re-rolls (0 = static). |
