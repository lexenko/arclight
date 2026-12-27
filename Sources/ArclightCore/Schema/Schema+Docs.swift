import ArclightPrompts
import Foundation

extension Schema {
    private static func defaultText(_ f: Field) -> String {
        f.defaultValue.map { " Default \($0.compactDescription)." } ?? ""
    }

    private static func fieldLines(_ fields: [Field], indent: String = "  ") -> String {
        fields.map { f in
            "\(indent)\(f.name) (\(f.kind.name)) — \(f.doc)\(defaultText(f))"
                + (f.canDisable ? " Set false to turn off." : "") + (f.animatable ? "" : " Not animatable.")
        }.joined(separator: "\n")
    }

    private static func nestedObjects(_ fields: [Field]) -> [ObjectSchema] {
        var out: [ObjectSchema] = [], seen = Set<String>()
        func visit(_ fs: [Field]) {
            for f in fs {
                let o: ObjectSchema?
                switch f.kind {
                case .object(let x), .list(let x), .numberOrObject(let x): o = x
                default: o = nil
                }
                if let o, seen.insert(o.name).inserted { out.append(o); visit(o.fields) }
            }
        }
        visit(fields)
        return out
    }

    public static func reference(type: String) -> String {
        guard let n = node(type) else { return "" }
        var s = "# \(type) — \(n.label)\(n.is3D ? " (3D)" : "")\n\(n.doc)\nProperties:\n" + fieldLines(n.fields)
        for o in nestedObjects(n.fields) { s += "\n\n## \(o.name) {…} — \(o.doc)\n" + fieldLines(o.fields) }
        return s
    }

    public static var transformReference: String {
        "# Common properties (every layer)\n" + fieldLines(transform + motionCommon)
            + "\n\n# Effects (text, shape, symbol, image, group)\n" + fieldLines(layerEffects + motionEffects)
    }

    private static let effectAnimation = Prompt.text("Runtime/Tools/Guide/effect-animation")

    /// Show where an effect belongs as well as the names accepted inside it.
    public static func effectReference(_ name: String) -> String? {
        let fields = layerEffects + motionEffects
        let nested = nestedObjects(fields)
        if name == "effects" {
            let sections = nested.map { obj in
                let path = effectsObject.fields.contains { $0.name == obj.name } ? "effects.\(obj.name)" : obj.name
                return "## \(path) — \(obj.doc)\n" + fieldLines(obj.fields)
            }
            return "# Layer properties (text, shape, symbol, image, group)\n" + fieldLines(fields)
                + "\n\n" + effectAnimation + "\n\n" + sections.joined(separator: "\n\n")
        }
        if let field = fields.first(where: { $0.name == name }) {
            let detail = nested.first { $0.name == name }.map { "\n" + fieldLines($0.fields) } ?? ""
            return "# Layer property\n" + fieldLines([field]) + detail
        }
        let key = name.hasPrefix("effects.") ? String(name.dropFirst("effects.".count)) : name
        guard let field = effectsObject.fields.first(where: { $0.name == key }) else { return nil }
        let detail = nested.first { $0.name == key }.map { "\n" + fieldLines($0.fields) } ?? ""
        return "# Layer property effects.\(key)\n" + fieldLines([field]) + detail + "\n\n" + effectAnimation
    }

    public static var sceneReference: String {
        var s = "# Scene settings (scene_create args / scene_apply {\"op\":\"scene\"})\n" + fieldLines(sceneFields)
        for o in nestedObjects(sceneFields) { s += "\n\n## \(o.name) {…} — \(o.doc)\n" + fieldLines(o.fields) }
        return s
    }

    public static func markdown() -> String {
        var md =
            "# Arclight scene format\n\nGenerated from the schema in `Sources/ArclightCore/Schema/`. Do not edit by hand.\n\n"
            + "For a new film, use `arclight prompts story,world` or the MCP `guide` topic `story,world` before writing the script.\n\n"
            + "A colour is \"#RRGGBB\", \"#RRGGBBAA\", [r, g, b, a] (0–1), a name, a theme token such as \"$fg\", "
            + "or a token colour at NN % alpha (0–100) such as \"$fg@25\".\n\n"
        func table(_ fields: [Field]) -> String {
            "| Property | Kind | Default | Description |\n|---|---|---|---|\n"
                + fields.map { f in
                    "| `\(f.name)` | \(f.kind.name.replacingOccurrences(of: "|", with: "\\|")) | \(f.defaultValue.map { "`\($0.compactDescription)`" } ?? "") | \(f.doc)\(f.canDisable ? " `false` turns it off." : "")\(f.animatable ? "" : " Not animatable.") |"
                }.joined(separator: "\n")
        }
        md += "## Common properties\n\n" + table(transform + motionCommon) + "\n\n"
        md +=
            "## Effects for text, shape, symbol, image and group layers\n\n" + table(layerEffects + motionEffects)
            + "\n\n"
        for n in nodes {
            md +=
                "## `\(n.type)` — \(n.label)\n\n\(n.doc)\n\n"
                + (n.fields.isEmpty ? "_Only the common properties._" : table(n.fields)) + "\n\n"
        }
        md += "## Scene settings\n\n" + table(sceneFields) + "\n\n"
        for o in nestedObjects(sceneFields + nodes.flatMap(\.fields) + layerEffects + motionEffects) {
            md += "### `\(o.name)` object\n\n\(o.doc)\n\n" + table(o.fields) + "\n\n"
        }
        return md
    }
}
