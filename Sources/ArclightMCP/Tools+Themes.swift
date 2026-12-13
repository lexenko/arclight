import ArclightCore
import Foundation

extension MCPServer {
    static let themePresetListTool = "theme_presets"

    func themeTools() -> [Tool] {
        [
            Tool(
                name: MCPServer.themePresetListTool,
                description: "List built-in and saved theme presets with $tokens.",
                schema: schema([:]), readOnly: true
            ) { [unowned self] _ in
                let current = store.flatMap { ThemePresets.current($0.project.theme) }
                let lines = ThemePresets.all().map { p -> String in
                    let tag = (p.isBuiltIn ? "" : " [saved]") + (p.id == current?.id ? " [current]" : "")
                    return "\(p.id) — \(p.name)\(tag): \(p.description ?? "")\n  tokens: " + compactJSON(p.tokens)
                }
                return text(
                    lines.joined(separator: "\n") + "\nStandard tokens: "
                        + ThemePresets.standardKeys.map { "$\($0) (\(ThemePresets.describe($0) ?? ""))" }.joined(
                            separator: ", "))
            },

            Tool(
                name: "theme_apply",
                description: "Apply a theme preset to the project.",
                schema: schema(["preset": prop("string")], required: ["preset"])
            ) { [unowned self] a in
                let s = try requireStore()
                let name = try a.str("preset")
                guard let preset = ThemePresets.get(name) else {
                    throw ToolError(
                        "unknown preset '\(name)' — available: \(ThemePresets.all().map(\.id).joined(separator: ", "))")
                }
                var p = s.project
                p.theme = ThemePresets.applying(preset, to: p.theme)
                try s.update(project: p)
                return text("applied \(preset.name) — theme: " + compactJSON(p.theme))
            },

            Tool(
                name: "theme_preset_save",
                description: "Save project theme tokens as a reusable preset.",
                schema: schema(
                    ["name": prop("string"), "description": prop("string")], required: ["name"])
            ) { [unowned self] a in
                let s = try requireStore()
                let saved = try ThemePresets.save(
                    name: try a.str("name"), tokens: s.project.theme, description: a["description"]?.string)
                return text("saved preset \(saved.id) (\(saved.tokens.count) tokens)")
            },
        ]
    }
}
