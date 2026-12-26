import Foundation

extension Schema {
    static let projector = ObjectSchema(
        "projector",
        "Projected spotlight with contact-hardening shadows. Models, boxes and opaque parts of 3D cards cast onto boxes and models. Use a target and enough range to reach the receiver.",
        [
            Field(
                "width", .number(min: 0, unit: "px"),
                "Source width in world pixels. Wider sources soften distant shadows and broaden reflections. Defaults to 2% of range."
            ),
            Field(
                "height", .number(min: 0, unit: "px"),
                "Source height, defaulting to width. Try a tall narrow strip on metal. Rotation turns the source."),
            Field("shadow", zeroToOne, "Strength of the cast shadows.", default: 1),
            Field(
                "haze", .number(min: 0, max: 4, step: 0.01),
                "Light scattered in air, cut by the same silhouettes. Start near 0.2 instead of layering a beam.",
                default: 0),
            Field(
                "dust", zeroToOne, "Fine moving motes visible only in the projected light. Wind carries them.",
                default: 0),
            Field("turbulence", zeroToOne, "Variation in haze density. Set to zero for still air.", default: 0.4),
            Field("scale", .number(min: 1, unit: "px"), "Size of the eddies in world pixels.", default: 180),
            Field(
                "wind", .vector(labels: ["x", "y", "z"], unit: "px/s"),
                "Haze drift in world space. Negative y rises.", default: [12, -7, 3]),
        ])

    static let surfaceFinish = Field(
        "finish",
        .object(
            ObjectSchema(
                "finish",
                "Studio surface under 3D lights. Set the layer's roughness for highlight width, then use a projector to reflect the shape of a light.",
                [
                    Field("metallic", zeroToOne, "From dielectric to metal tinted by the surface colour.", default: 0),
                    Field("coat", zeroToOne, "Clear glossy layer above the base material.", default: 0),
                    Field(
                        "brush", .number(min: -1, max: 1, step: 0.05),
                        "Directional polishing. Positive follows local X, negative follows local Y.", default: 0),
                    Field(
                        "circular", .bool,
                        "Turn the grain and brushing into concentric rings around local Z. Use on a centred dial with brush 0.8 and grain 0.3.",
                        default: false),
                    Field("grain", zeroToOne, "Fine surface relief fixed to the object.", default: 0),
                    Field(
                        "scale", .number(min: 0.1, unit: "px"),
                        "Grain spacing in local pixels, after fitting a model to size.", default: 3),
                    Field(
                        "contact", .number(min: 0, unit: "px"),
                        "Contact shading radius in world pixels. Try 60 on a tabletop to pick up shadow and reflected colour from nearby visible objects.",
                        default: 0),
                ])),
        "Reflective finish. Try metallic 0.9 and brush 0.6 with roughness 0.3 for satin metal.", canDisable: true)
}
