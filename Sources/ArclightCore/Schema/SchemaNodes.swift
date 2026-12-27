import Foundation

extension Schema {
    private static let emissive = Field(
        "emissive", .number(min: 0, max: 8, step: 0.1),
        "Extra linear brightness from the unshaded colour. Try 3 with bloom threshold 1.", default: 0)

    public static let nodes: [NodeSchema] = [
        NodeSchema(
            type: "text", label: "Text", icon: "textformat",
            doc:
                "Type with kinetic reveals, count-ups and an optional curved baseline. For straight text, x sets alignment and y marks the top of the capitals.",
            fields: [
                Field(
                    "text", .string(multiline: true),
                    "Text. \"{v}\" is replaced by value (count-ups); \\n breaks lines.", default: "Text"),
                Field("font", .font, "Font (PostScript name or a theme token like $display).", default: "$display"),
                Field("size", .number(min: 1, unit: "px"), "Font size.", default: 100),
                Field("color", .color, "Text colour.", default: "$fg"),
                emissive,
                Field("align", .choice(["left", "center", "right"]), "Alignment around x.", default: "left"),
                Field(
                    "maxWidth", .number(min: 0, unit: "px"), "Wrap text at this width. Zero disables wrapping.",
                    default: 0),
                Field(
                    "valign", .choice(["top", "middle", "bottom"]), "Vertical anchor for the text block.",
                    default: "top"),
                Field(
                    "runs", .json, "Inline spans [{text,font,size,bold,italic,tracking,color}]. Overrides plain text."),
                Field("tracking", .number(step: 0.5, unit: "px"), "Extra space between letters.", default: 0),
                Field("lineHeight", .number(min: 0.1, step: 0.05), "Line spacing as a multiple of size.", default: 1.1),
                Field("uppercase", .bool, "Render in capitals.", default: false),
                Field(
                    "value", .number(step: 1), "Number shown where the text has {v}; animate it for a count-up.",
                    default: 0),
                Field("decimals", .integer(min: 0, max: 6), "Decimal places for {v}.", default: 0),
                Field("thousands", .string(), "Thousands separator for {v}, e.g. \" \" or \",\".", advanced: true),
                Field("tabular", .bool, "Fixed-width digits so counters don't jitter.", default: false),
                Field("reveal", .object(reveal), "Kinetic entrance (per char/word/line)."),
                Field(
                    "textChange", .object(textChange), "Match words or letters between text keyframes.",
                    label: "Match text", canDisable: true),
                Field(
                    "textAccent", .object(textAccent), "Pass emphasis across a readable line.", label: "Emphasis",
                    canDisable: true),
                Field(
                    "baseline", .object(textBaseline),
                    "Live text on a cubic Bézier in local pixels. Animate offset for travel, or keyframe the whole object to reshape the curve.",
                    canDisable: true),
            ], is3D: false),
        NodeSchema(
            type: "shape", label: "Shape", icon: "square.on.circle",
            doc:
                "Rectangle, ellipse, line or cubic Bezier. Rect/ellipse are centred on x,y; a line or curve starts at x,y.",
            fields: [
                Field(
                    "shape", .choice(["rect", "ellipse", "line", "bezier"]), "Kind of shape.", default: "rect",
                    animatable: false),
                Field("width", .number(min: 0, unit: "px"), "Width (rect/ellipse).", default: 200),
                Field("height", .number(min: 0, unit: "px"), "Height (rect/ellipse).", default: 200),
                Field("radius", .number(min: 0, unit: "px"), "Corner radius (rect).", default: 0),
                Field("fill", .paint, "Fill. " + gradientDoc, default: "$fg"),
                emissive,
                Field("stroke", .color, "Outline colour (line colour for lines)."),
                Field("strokeWidth", .number(min: 0, step: 0.5, unit: "px"), "Outline / line thickness.", default: 0),
                Field(
                    "to", .vector(labels: ["dx", "dy"], unit: "px"), "Line end, relative to its start.",
                    default: [200, 0]),
                Field(
                    "trim", .vector(labels: ["start", "end"]),
                    "Visible part of a line or curve, 0–1 (animate to draw on).",
                    default: [0, 1]),
                Field(
                    "c1", .vector(labels: ["dx", "dy"], unit: "px"), "First Bezier control relative to start.",
                    default: [50, -50]),
                Field(
                    "c2", .vector(labels: ["dx", "dy"], unit: "px"), "Second Bezier control relative to start.",
                    default: [150, 50]),
                Field("cap", .choice(["butt", "round"]), "Line ends.", default: "butt"),
            ], is3D: false),
        NodeSchema(
            type: "symbol", label: "Symbol", icon: "star.square",
            doc:
                "One vector symbol from a symbol pack (the same ones repeaters use: \"basic/star\", \"chess/knight\", project/user packs), centred on x,y. Fill, opacity, transform and keyframes work like any 2D layer.",
            fields: [
                Field(
                    "symbol", .symbol, "Symbol id \"pack/name\" (see symbol_list).", default: .string(defaultSymbol),
                    animatable: false),
                Field(
                    "size", .number(min: 0, unit: "px"),
                    "Height of a full-height symbol (shorter symbols such as a pawn keep their proportion).",
                    default: 200),
                Field("fill", .color, "Colour.", default: "$fg"),
            ], is3D: false),
        NodeSchema(
            type: "image", label: "Image", icon: "photo",
            doc:
                "A picture or movie from assets/, centred on x,y. Movies play at layer-local time. Set in to -1 to start one second into the movie at scene time zero. Audio is separate.",
            fields: [
                Field("src", .asset("image"), "File in assets/ (or an absolute path).", animatable: false),
                Field("width", .number(min: 1, unit: "px"), "Width (keeps aspect if height is unset)."),
                Field("height", .number(min: 1, unit: "px"), "Height (keeps aspect if width is unset)."),
                Field(
                    "fit", .choice(["stretch", "cover", "contain"]),
                    "With both width and height: stretch the picture, fill the box and crop (cover), or fit inside it (contain).",
                    default: "stretch", animatable: false),
                Field(
                    "crop", .vector(labels: ["x", "y", "w", "h"]),
                    "Part of the picture to show, as fractions of it: [x, y, w, h], e.g. [0.2, 0, 0.6, 1] keeps the middle.",
                    default: [0, 0, 1, 1], advanced: true),
                Field(
                    "depth", .asset("image"),
                    "Depth map (white = near, see image_depth): with \"3d\" the picture becomes a relief that stands out towards the camera, for parallax.",
                    animatable: false),
                Field(
                    "depthAmount", .number(min: 0, unit: "px"), "How far the nearest parts of a relief come forward.",
                    default: 200),
                Field(
                    "segments", .integer(min: 8, max: 512), "Relief mesh detail along the picture's longer side.",
                    default: 160, advanced: true),
            ], is3D: false),
        NodeSchema(
            type: "group", label: "Group", icon: "folder",
            doc:
                "Moves, fades and times its children together (children set \"parent\"). Add blend, mask, effects or a 2D camera to composite the whole group as one layer.",
            fields: [
                Field(
                    "camera", .object(camera2D), "2D camera (zoom/pan) over the group's children, with parallax.",
                    canDisable: true)
            ], is3D: false),
        NodeSchema(
            type: "repeater", label: "Repeater", icon: "circle.grid.3x3",
            doc:
                "Many copies of a symbol standing on a floor in 3D: crowds, fields of icons, charts of dots. Per-copy values via instance.",
            fields: [
                Field(
                    "layout", .choice(["grid", "scatter", "ring", "points"]), "Arrangement.", default: "grid",
                    animatable: false),
                Field("cols", .integer(min: 1), "Columns (grid).", default: 10),
                Field("rows", .integer(min: 1), "Rows (grid).", default: 10),
                Field("spacing", .numberOrVector(labels: ["x", "z"]), "Distance between copies (grid).", default: 100),
                Field("jitter", zeroToOne, "Random offset as a fraction of spacing (grid).", default: 0),
                Field("count", .integer(min: 0), "Number of copies (scatter, ring).", default: 100),
                Field(
                    "area", .vector(labels: ["w", "d"], unit: "px"), "Area to scatter over.", default: [1000, 1000]),
                Field("radius", .number(min: 0, unit: "px"), "Ring radius.", default: 300),
                Field("points", .json, "Explicit positions [[x,z], …] (points).", advanced: true),
                Field("seed", .number(step: 1), "Random seed for jitter, scatter and variant picks.", default: 1),
                Field("items", .list(item), "What each copy looks like (variants by weight)."),
                Field("color", .color, "Sprite colour.", default: "$fg"),
                Field("instance", .object(instance), "Per-copy values (expressions with i, n)."),
                Field(
                    "facing", .choice(["camera", "fixed"]), "Billboards face the camera, or keep their yaw.",
                    default: "camera"),
                Field("rim", .number(min: 0, step: 0.05), "Edge highlight strength on lit copies.", default: 0.8),
                Field("rimColor", .color, "Edge highlight colour.", default: "$fg"),
                Field("ground", .object(ground), "Floor.", canDisable: true),
                Field("ambient", .object(ambient), "Soft wash of light under the repeater.", canDisable: true),
                Field("pool", .object(pool), "Spotlight pool under lit copies.", canDisable: true),
                Field("contact", .object(contact), "Contact shadow under every copy.", canDisable: true),
                Field("cone", .object(cone), "Light cone above lit copies.", canDisable: true),
                Field("shadow", .object(shadow), "Silhouette shadow on the floor.", canDisable: true),
                Field("beam", .object(beam), "Soft light beam above lit copies.", canDisable: true),
            ], is3D: true),
        NodeSchema(
            type: "light", label: "Light", icon: "lightbulb",
            doc:
                "Set kind, range, target or projector to light boxes and models from x,y,z. A target implies a spot unless kind is point. Add projector for shadows, scattered light and dust. Without these properties the light draws a floor pool with an optional vertical beam. Put the pool at the floor or table surface and use pool blend \"light\" over a texture. Numeric settings inside projector, pool, beam and cone can be keyframed individually.",
            fields: [
                Field("kind", .choice(["point", "spot"]), "Point shines in every direction. Spot follows the aim."),
                Field("color", .color, "Colour of the 3D light and default colour of its shafts.", default: "#FFFFFF"),
                Field("intensity", .number(min: 0, step: 0.05), "Brightness of the 3D light.", default: 1),
                Field("range", .number(min: 0, unit: "px"), "Distance where the 3D light fades to zero.", default: 600),
                Field(
                    "target", .vector(labels: ["x", "y", "z"], unit: "px"),
                    "Aim point in world space. Without one, spot lights and aimed shafts follow local +Z turned by rotationX and rotationY."
                ),
                Field(
                    "innerAngle", .number(min: 0, max: 89, unit: "°"), "Spot half angle where the edge fade begins.",
                    default: 20, advanced: true),
                Field(
                    "outerAngle", .number(min: 0.5, max: 89, unit: "°"),
                    "Spot half angle where the light fades to zero.",
                    default: 35, advanced: true),
                Field(
                    "projector", .object(projector),
                    "Cast shadows and optional volumetric light. Use spot or omit kind.",
                    canDisable: true),
                Field("pool", .object(pool), "Floor decal. 3D emitters only draw it when explicitly set."),
                Field(
                    "beam", .object(lightBeam), "Optional soft shaft along the aim of a 3D emitter.", canDisable: true),
                Field(
                    "cone", .object(lightCone), "Optional widening atmospheric shaft along the aim.", canDisable: true),
            ], is3D: true),
        NodeSchema(
            type: "box", label: "Box", icon: "cube",
            doc:
                "A box in 3D centred on x,y,z: furniture, blocks, or a whole room with \"inside\": true (you see its inner walls, floor and ceiling; from outside, the near walls drop away like a dollhouse). Each face takes a colour or an image. y points down: top is the ceiling, bottom the floor.",
            fields: [
                Field(
                    "size", .vector(labels: ["w", "h", "d"], unit: "px"), "Width, height and depth.",
                    default: [400, 400, 400]),
                Field("color", .color, "Colour of every face without its own.", default: "$fg"),
                emissive,
                Field(
                    "inside", .bool, "Show the inner faces (a room) instead of the outer ones.", default: false,
                    animatable: false),
                Field(
                    "shade", zeroToOne, "How much faces darken away from the light (0 = flat colour).", default: 0.3),
                Field(
                    "roughness", zeroToOne, "Softness of reflections under 3D lighting.", default: 0.7, advanced: true),
                surfaceFinish,
                Field(
                    "light", .vector(labels: ["x", "y", "z"]),
                    "Direction towards the light, in the scene (y up is negative).", default: [-0.4, -1, -0.6],
                    advanced: true),
                Field("front", .object(boxFace), "Face towards the default camera (z − d/2).", canDisable: true),
                Field("back", .object(boxFace), "Far face (z + d/2): a room's back wall.", canDisable: true),
                Field("left", .object(boxFace), "Left face (x − w/2).", canDisable: true),
                Field("right", .object(boxFace), "Right face (x + w/2).", canDisable: true),
                Field("top", .object(boxFace), "Top face (y − h/2): a room's ceiling.", canDisable: true),
                Field("bottom", .object(boxFace), "Bottom face (y + h/2): a room's floor.", canDisable: true),
            ], is3D: true),
        NodeSchema(
            type: "model", label: "Model", icon: "cube.transparent",
            doc:
                "A 3D model (.glb, .gltf, .obj, .usdz, …) from assets/, centred on x,y,z and scaled so its largest side is size px. Lit and solid: it hides what's behind it. Make one with model_generate. Move, turn (rotationX, rotationY, rotation) and keyframe it like any layer. A .glb/.gltf with animation (bones, shape keys, moving parts) plays its first clip on loop by default: pick another with clip, set clipSpeed, give each copy its own clipOffset so a crowd doesn't move in step, or drive it with clipTime.",
            fields: [
                Field("src", .asset("model"), "Model file in assets/ (or an absolute path).", animatable: false),
                Field("size", .number(min: 0, unit: "px"), "Largest side of the model.", default: 400),
                Field(
                    "pivot", .choice(["center", "bottom"]),
                    "Where x,y,z is: the model's centre, or the middle of its base (to stand it on a floor).",
                    default: "center", animatable: false),
                Field("color", .color, "Tint: replaces plain colours, multiplies textures."),
                emissive,
                Field(
                    "material", .choice(["matte", "glossy", "clay"]),
                    "Surface: matte, glossy (highlight), clay (soft rim, mannequin look).", default: "matte",
                    animatable: false),
                Field("shade", zeroToOne, "How much the side away from the light darkens.", default: 0.7),
                Field(
                    "roughness", zeroToOne, "Softness of reflections under 3D lighting (defaults to material).",
                    advanced: true),
                Field("rim", .number(min: 0, step: 0.05), "Extra edge light, for a silhouette glow.", default: 0),
                surfaceFinish,
                Field(
                    "light", .vector(labels: ["x", "y", "z"]),
                    "Direction towards the light, in the scene (y up is negative).", default: [-0.4, -1, -0.6]),
                Field(
                    "clip", .string(),
                    "The model's own animation to play: a clip name or number (empty: the first; \"none\": stand still on the first frame).",
                    default: "", animatable: false),
                Field(
                    "clipSpeed", .number(step: 0.05),
                    "Playback speed of the clip (2 = twice as fast, negative = backwards).",
                    default: 1),
                Field(
                    "clipOffset", .number(step: 0.05, unit: "s"),
                    "Seconds into the clip at the layer's start: different offsets put copies out of step.", default: 0),
                Field(
                    "clipLoop", .bool, "Loop the clip; off holds its last frame.", default: true, animatable: false),
                Field(
                    "clipTime", .number(min: 0, step: 0.05, unit: "s"),
                    "Show the clip at exactly this time (keyframe it to scrub); overrides speed and offset.",
                    advanced: true),
            ], is3D: true),
    ]

    public static let always3D: Set<String> = ["repeater", "light", "box", "model"]

    static let boxFace = ObjectSchema(
        "face", "One face of a box.",
        [
            Field("color", .color, "Colour (tints the image when there is one)."),
            Field("emissive", emissive.kind, "Override the box's emissive value for this face."),
            Field("src", .asset("image"), "Image stretched over the face (or tiled with tile).", animatable: false),
            Field(
                "tile", .vector(labels: ["u", "v"]), "How many times the image repeats across the face.",
                default: [1, 1]),
        ])

    public static let defaultSymbol = "basic/star"

    public static func node(_ type: String) -> NodeSchema? { nodes.first { $0.type == type } }

    public static func fields(for type: String) -> [Field] {
        var f = transform + motionCommon
        if effectTypes.contains(type) || type == "group" { f += layerEffects + motionEffects }
        return f + (node(type)?.fields ?? [])
    }

    public static let effectTypes: Set<String> = ["text", "shape", "symbol", "image"]

    public static let motionCommon: [Field] = [
        Field(
            "parallax", .number(unit: "px"),
            "Depth on a 2D camera group's plane: 0 moves with the camera, positive lags (farther), negative leads (nearer).",
            default: 0, advanced: true),
        Field(
            "step", .number(min: 1, step: 1),
            "Hold each pose for N frames (2 = animate on twos). Applies to this layer and its children.", default: 1,
            animatable: false, advanced: true),
    ]

    public static let motionEffects: [Field] = [
        Field(
            "key", .object(keyObject), "Remove a background colour (ink) or key by brightness (luma).", canDisable: true
        ),
        Field("duotone", .object(duotoneObject), "Map brightness onto two colours.", canDisable: true),
        Field("grain", .object(grainObject), "Textured film grain on this layer.", canDisable: true),
        Field("boil", .object(boilObject), "Hand-drawn line wobble (re-traced edges).", canDisable: true),
    ]

    static let camera2D = ObjectSchema(
        "camera2D", "A 2D camera over the group's children: zoom and pan, with per-child parallax.",
        [
            Field("zoom", .number(min: 0.01, step: 0.05), "Magnification of the focal plane.", default: 1),
            Field("x", .number(unit: "px"), "Horizontal pan.", default: 0),
            Field("y", .number(unit: "px"), "Vertical pan.", default: 0),
            Field(
                "center", .vector(labels: ["x", "y"], unit: "px"), "Zoom pivot in the group's pixels.", default: [0, 0]),
            Field(
                "distance", .number(min: 1, unit: "px"), "Parallax strength: larger = weaker depth effect.",
                default: 1000, advanced: true),
        ])

    static let keyObject = ObjectSchema(
        "key", "Key out a colour or a brightness range.",
        [
            Field(
                "mode", .choice(["ink", "luma"]),
                "ink: remove the key colour (paper) leaving the ink. luma: keep the bright areas.", default: "ink",
                animatable: false),
            Field("color", .color, "Key colour for ink (the paper to remove).", default: "#FFFFFF"),
            Field(
                "tolerance", .number(min: 0, max: 1, step: 0.01),
                "Ink: how close to the key colour still gets removed. Luma: brightness threshold.", default: 0.1),
            Field("softness", .number(min: 0, max: 1, step: 0.01), "Edge softness of the key.", default: 0.1),
            Field("invert", .bool, "Keep what would be removed.", default: false, animatable: false),
        ])

    static let duotoneObject = ObjectSchema(
        "duotone", "Two-colour ramp by brightness.",
        [
            Field("shadows", .color, "Colour for dark areas.", default: "#000000"),
            Field("highlights", .color, "Colour for bright areas.", default: "#FFFFFF"),
        ])

    static let grainObject = ObjectSchema(
        "grain", "Clumped film grain (reads as stock, not per-pixel static).",
        [
            Field("amount", .number(min: 0, max: 1, step: 0.01), "Grain strength.", default: 0.1),
            Field("size", .number(min: 1, max: 16, step: 0.5, unit: "px"), "Grain clump size.", default: 2),
            Field(
                "rate", .number(min: 0, max: 60, step: 1, unit: "fps"), "How often the grain re-rolls (0 = static).",
                default: 12),
        ])

    static let boilObject = ObjectSchema(
        "boil", "Hand-drawn wobble: edges re-roll on a stepped clock like re-traced animation.",
        [
            Field("amount", .number(min: 0, max: 20, step: 0.5, unit: "px"), "Wobble amplitude.", default: 1.5),
            Field(
                "rate", .number(min: 0, max: 60, step: 1, unit: "fps"), "How often the wobble re-rolls (0 = static).",
                default: 8),
        ])

    public static func field(_ type: String, _ name: String) -> Field? { fields(for: type).first { $0.name == name } }

    public static func nestedKeys(type: String, prop: String, key: String, _ value: JSONValue) -> [Keyframe]? {
        guard value.object?["k"] != nil, let f = field(type, prop)?.kind.objectSchema?.field(key),
            f.kind.isNumeric, f.animatable, case .keys(let ks)? = try? Prop(json: value)
        else { return nil }
        return ks
    }
}
