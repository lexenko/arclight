import ArclightCore
import Foundation

extension MCPServer {
    func styleTools() -> [Tool] {
        [
            styleGetTool(),
            styleSetTool(),
            stylePresetsTool(),
            styleApplyTool(),
            styleSaveTool(),
            styleDeleteTool(),
        ]
    }

    private func styleGetTool() -> Tool {
        Tool(
            name: "style_get",
            description: chat
                ? "Read the project's visual style. For requested reuse across projects, use style_presets."
                : "Read the project's persistent visual style guide (.arclight/style.json) and saved global styles.",
            schema: schema([:]), readOnly: true
        ) { [unowned self] _ in
            let s = try requireStore()
            var lines: [String] = []
            if let cur = StyleLibrary.readProject(s.url) {
                lines.append("project style (\(cur.id)):")
                lines.append(cur.promptBlock(projectAssetsURL: s.assetsURL))
            } else {
                lines.append("No project visual style set. Explore looks in drafts and save the approved direction.")
            }
            // Keep unrelated commissions out of the artist's context until the user asks to reuse a preset.
            let saved = chat ? [] : StyleLibrary.all()
            if !saved.isEmpty {
                lines.append("saved global styles (use style_apply to load into this project):")
                for p in saved {
                    lines.append("  \(p.id) — \(p.name): \(p.summary.isEmpty ? p.medium : p.summary)")
                }
            }
            return text(lines.joined(separator: "\n"))
        }
    }

    private func styleSetTool() -> Tool {
        Tool(
            name: "style_set",
            description:
                "Save/update the project's persistent visual style guide across chats (medium, palette, composition, motion, prompt_prefix, avoid, reference images, asset strategy). Optionally save_to_library:true for reuse in new projects.",
            schema: schema([
                "name": prop("string", "Style name"),
                "summary": prop("string", "One-line look & mood summary"),
                "medium": prop("string", "Rendering medium, ink/engraving texture, line weight, 2D vs 3D craft"),
                "palette": prop("string", "Colors, contrast, accents"),
                "composition": prop("string", "Camera angle, perspective, framing, lighting"),
                "motion": prop("string", "Preferred motion feel, rhythm, transitions"),
                "prompt_prefix": prop("string", "Consistent style prefix to use in image generation prompts"),
                "pipeline": prop(
                    "string", "Layer strategy: sprites, cutouts, vector, stage3D, plates or auto to clear."),
                "asset_strategy": prop(
                    "string",
                    "How image_generate picks a provider without an explicit model: auto (setting), free-first (Token Plan, never silently paid), quality (fal.ai first, still per-call approval)",
                    extra: ["enum": .array(StyleProfile.AssetStrategy.allCases.map { .string($0.rawValue) })]),
                "avoid": prop(
                    "array", "Replace list of rejected elements/styles", extra: ["items": ["type": "string"]]),
                "add_avoid": prop(
                    "array", "Append explicit project-wide exclusions", extra: ["items": ["type": "string"]]),
                "remove_avoid": prop("array", "Remove entries from avoid", extra: ["items": ["type": "string"]]),
                "references": prop(
                    "array", "Replace reference image assets in assets/", extra: ["items": ["type": "string"]]),
                "add_reference": prop("string", "Asset name in assets/ or file path to import as style reference"),
                "remove_reference": prop("string", "Asset name to remove from references"),
                "theme_tokens": prop(
                    "object", "Theme tokens for this style (or pass clear:true to remove project style)"),
                "capture_theme": prop("boolean", "Capture current project.theme tokens into this style"),
                "save_to_library": prop("boolean", "Also save globally for reuse across projects"),
                "clear": prop("boolean", "Remove the project's visual style"),
            ])
        ) { [unowned self] a in
            let s = try requireStore()
            if a["clear"]?.bool == true {
                try StyleLibrary.writeProject(nil, project: s.url)
                return text("cleared project visual style")
            }
            var cur = StyleLibrary.readProject(s.url) ?? StyleProfile(name: s.project.name)
            if let v = a["name"]?.string { cur.name = v }
            if cur.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { cur.name = s.project.name }
            if let v = a["summary"]?.string { cur.summary = v }
            if let v = a["medium"]?.string { cur.medium = v }
            if let v = a["palette"]?.string { cur.palette = v }
            if let v = a["composition"]?.string { cur.composition = v }
            if let v = a["motion"]?.string { cur.motion = v }
            if let v = a["prompt_prefix"]?.string { cur.promptPrefix = v }
            if let raw = a["pipeline"]?.string {
                guard raw == "auto" || StyleProfile.Pipeline(rawValue: raw) != nil else {
                    throw ToolError("Unknown layer pipeline")
                }
                cur.pipeline = StyleProfile.Pipeline(rawValue: raw)
            }
            if let raw = a["asset_strategy"]?.string {
                let clean = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                guard let strategy = StyleProfile.AssetStrategy(rawValue: clean) else {
                    throw ToolError("asset_strategy must be auto, free-first or quality")
                }
                cur.assetStrategy = strategy
            }

            if let arr = a["avoid"]?.array {
                cur.avoid = Self.cleanStrings(arr.compactMap(\.string))
            }
            if let addArr = a["add_avoid"]?.array {
                cur.avoid = Self.appendUnique(cur.avoid, addArr.compactMap(\.string))
            } else if let one = a["add_avoid"]?.string {
                cur.avoid = Self.appendUnique(cur.avoid, [one])
            }
            if let remArr = a["remove_avoid"]?.array {
                let drop = Set(remArr.compactMap(\.string).map { $0.lowercased() })
                cur.avoid.removeAll { drop.contains($0.lowercased()) }
            }

            if let refs = a["references"]?.array {
                let previous = cur.references.first
                cur.references = try refs.compactMap(\.string).map { try resolveStyleRef($0, store: s) }
                if previous != cur.references.first { cur.referenceType = nil }
            }
            if let addRef = a["add_reference"]?.string {
                let name = try resolveStyleRef(addRef, store: s)
                cur.references = Self.appendUnique(cur.references, [name])
            }
            if let remRef = a["remove_reference"]?.string {
                if cur.references.first == remRef { cur.referenceType = nil }
                cur.references.removeAll { $0 == remRef }
            }

            if let tokens = a["theme_tokens"]?.object {
                cur.themeTokens = tokens.isEmpty ? nil : tokens
            } else if a["capture_theme"]?.bool == true && !s.project.theme.isEmpty {
                cur.themeTokens = s.project.theme
            }

            try StyleLibrary.writeProject(cur, project: s.url)
            var savedGlobal: StyleProfile?
            if a["save_to_library"]?.bool == true {
                if cur.themeTokens == nil && !s.project.theme.isEmpty {
                    cur.themeTokens = s.project.theme
                    try StyleLibrary.writeProject(cur, project: s.url)
                }
                savedGlobal = try StyleLibrary.saveToLibrary(cur, fromProject: s.url)
            }
            let header = savedGlobal.map { "saved project style & global preset '\($0.id)'" } ?? "saved project style"
            let latest = StyleLibrary.readProject(s.url) ?? cur
            return text(header + "\n" + latest.promptBlock(projectAssetsURL: s.assetsURL))
        }
    }

    private func stylePresetsTool() -> Tool {
        Tool(
            name: "style_presets",
            description: "List saved cross-project visual style presets from your global Arclight library.",
            schema: schema([:]), readOnly: true
        ) { [unowned self] _ in
            let list = StyleLibrary.all()
            if list.isEmpty {
                return text("no saved global visual styles yet — set one with style_set and save it with style_save.")
            }
            let currentId = store.flatMap { StyleLibrary.readProject($0.url)?.id }
            let lines = list.map { p -> String in
                let tag = p.id == currentId ? " [active]" : ""
                let refs = p.references.isEmpty ? "" : " · \(p.references.count) ref(s)"
                let desc = p.summary.isEmpty ? p.medium : p.summary
                return "\(p.id) — \(p.name)\(tag)\(refs): \(desc)"
            }
            return text(lines.joined(separator: "\n"))
        }
    }

    private func styleApplyTool() -> Tool {
        Tool(
            name: "style_apply",
            description:
                "Apply a saved global visual style preset to this project, importing its reference assets and optionally theme tokens.",
            schema: schema(
                [
                    "style": prop("string", "Style id or name from style_presets"),
                    "apply_theme": prop("boolean", "Merge style's theme tokens into the project (default true)"),
                ], required: ["style"])
        ) { [unowned self] a in
            let s = try requireStore()
            let query = try a.str("style")
            let mergeTheme = a["apply_theme"]?.bool ?? true
            let res = try StyleLibrary.applyToProject(query, store: s, mergeTheme: mergeTheme)
            var out = "applied style '\(res.style.name)' (\(res.style.id))"
            if !res.importedRefs.isEmpty {
                out += "\nimported refs: " + res.importedRefs.joined(separator: ", ")
            }
            out += "\n" + res.style.promptBlock(projectAssetsURL: s.assetsURL)
            return text(out)
        }
    }

    private func styleSaveTool() -> Tool {
        Tool(
            name: "style_save",
            description:
                "Save the current project's visual style (and its reference assets & theme) into the global library for reuse in all projects.",
            schema: schema([
                "name": prop("string", "Override style preset name (optional)")
            ])
        ) { [unowned self] a in
            let s = try requireStore()
            guard var cur = StyleLibrary.readProject(s.url) else {
                throw ToolError("no project visual style yet — set it first with style_set")
            }
            if let n = a["name"]?.string?.trimmingCharacters(in: .whitespacesAndNewlines), !n.isEmpty {
                cur.name = n
                cur.id = Naming.slug(n, fallback: "style")
            }
            if cur.themeTokens == nil && !s.project.theme.isEmpty {
                cur.themeTokens = s.project.theme
            }
            let saved = try StyleLibrary.saveToLibrary(cur, fromProject: s.url)
            try StyleLibrary.writeProject(saved, project: s.url)
            return text(
                "saved global style '\(saved.id)' (\(saved.references.count) ref(s))\n"
                    + saved.promptBlock(projectAssetsURL: s.assetsURL))
        }
    }

    private func styleDeleteTool() -> Tool {
        Tool(
            name: "style_delete",
            description: "Delete a saved global visual style preset from the library.",
            schema: schema(["style": prop("string", "Style id or name")], required: ["style"])
        ) { a in
            let target = try a.str("style")
            try StyleLibrary.deleteFromLibrary(target)
            return text("deleted global style '\(target)'")
        }
    }

    private func resolveStyleRef(_ raw: String, store s: ProjectStore) throws -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw ToolError("reference asset path is empty") }
        if trimmed.contains("/") {
            return try s.importAsset(from: authorization.externalFile(URL(expandingPath: trimmed), in: s))
        }
        let name = try SafeName.component(trimmed, what: "reference asset")
        let asset = s.assetsURL.appendingPathComponent(name)
        guard FileManager.default.fileExists(atPath: asset.path) else {
            throw ToolError("no asset '\(name)' in project assets/")
        }
        return name
    }

    private static func cleanStrings(_ list: [String]) -> [String] {
        appendUnique([], list)
    }

    private static func appendUnique(_ existing: [String], _ additions: [String]) -> [String] {
        var out = existing
        var seen = Set(existing.map { $0.lowercased() })
        for raw in additions {
            let clean = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !clean.isEmpty, seen.insert(clean.lowercased()).inserted else { continue }
            out.append(clean)
        }
        return out
    }
}
