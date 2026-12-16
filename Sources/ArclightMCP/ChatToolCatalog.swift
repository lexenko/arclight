import ArclightCore

extension MCPServer {
    /// Compact discovery in editor sessions. External clients retain the full
    /// stable catalog. Omitted tools still use the same authorization closures.
    func advertisedTools() -> [Tool] {
        guard chat else { return tools }
        let thumbnails = store?.project.workspace == "thumbnail"
        let library = Set([
            "style_presets", "style_save", "style_apply", "style_delete", "theme_presets", "theme_save", "theme_delete",
            "theme_apply", "template_save", "template_list", "template_instantiate", "script_set", "script_import",
            "symbol_save",
        ])
        let extra = tools.filter { tool in
            let name = tool.name
            if library.contains(name) { return true }
            if thumbnails {
                return name.hasPrefix("sound_") || name.hasPrefix("audio_") || name == "voice_generate"
                    || name == "mix_check"
            }
            return name.hasPrefix("thumbnail_") || name.hasPrefix("reference_")
        }
        let names = extra.map(\.name)
        let selector = prop("string", nil, extra: ["enum": .array(names.map(JSONValue.string))])
        let compact = Tool(
            name: "workspace_tool",
            description: "Omit arguments to read a tool schema. Supply arguments (even {}) to run it.",
            schema: schema(["name": selector, "arguments": prop("object")], required: ["name"])
        ) { args in
            let name = try args.str("name")
            guard let tool = extra.first(where: { $0.name == name }) else { throw ToolError("Unknown workspace tool") }
            guard let raw = args["arguments"] else { return text(tool.description + "\n" + compactJSON(tool.schema)) }
            guard let arguments = raw.object else { throw ToolError("arguments must be an object") }
            return try tool.run(arguments)
        }
        return tools.filter { !names.contains($0.name) } + [compact]
    }
}
