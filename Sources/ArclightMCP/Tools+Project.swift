import ArclightCore
import ArclightPrompts
import Foundation

extension MCPServer {
    static func canvasSize(_ v: JSONValue) throws -> [Int] {
        let message = "size must be [width, height], each from 16 to \(SafeNumber.maxCanvas)"
        guard let size = v.doubles, size.count == 2 else { throw ToolError(message) }
        do {
            return try size.map { try SafeNumber.int($0, "size", in: 16...SafeNumber.maxCanvas) }
        } catch { throw ToolError(message) }
    }

    static func frameRate(_ v: JSONValue) throws -> Double {
        guard let f = v.double, f > 0 else { throw ToolError("fps must be > 0") }
        return try SafeNumber.positive(f, "fps", max: SafeNumber.maxFPS)
    }

    func projectTools() -> [Tool] {
        [
            guideTool(),
            projectCreateTool(),
            projectOpenTool(),
            projectGetTool(),
            projectUpdateTool(),
            themeSetTool(),
            fontListTool(),
        ]
    }

    private func guideTool() -> Tool {
        Tool(
            name: "guide",
            description: Prompt.text("Runtime/Tools/guide", ["topics": Guide.topicNames.joined(separator: ", ")]),
            schema: schema([
                "topic": prop(
                    "string",
                    "Topic or comma-separated topics (e.g. \"story,world\" for a new film, \"quickstart,space\" for a 3D scene). Omit for index, all for full."
                ),
                "treatment": prop(
                    "string",
                    Prompt.text("Runtime/Tools/treatment")
                ),
            ]), readOnly: true
        ) { [unowned self] a in
            if a["topic"]?.string == "all" { return text(Guide.all) }
            if let t = a["topic"]?.string {
                guard let g = Guide.topic(t) else {
                    throw ToolError("unknown topic '\(t)' — topics: \(Guide.topicNames.joined(separator: ", "))")
                }
                guard let pitch = a["treatment"]?.string?.trimmingCharacters(in: .whitespacesAndNewlines),
                    !pitch.isEmpty,
                    g.contains(ArtDirection.guide) || g.contains(Guide.world),
                    let store, store.draftScenes.isEmpty,
                    !g.contains(Guide.world) || ProjectScript.read(store.url)?.isEmpty != false,
                    store.orderedScenes.allSatisfy({ scene in scene.nodes.allSatisfy { $0.type == "group" } }),
                    StyleLibrary.readProject(store.url)?.isEmpty != false
                else { return text(g) }
                let challenge = g.contains(Guide.world) ? Guide.challengePremise(pitch) : Guide.developTreatment(pitch)
                return text(g + "\n\n" + challenge)
            }
            return text(
                Guide.filmStart + "\nChoose topic (comma-separated, or all): "
                    + Guide.topicNames.joined(separator: ", "))
        }
    }

    private func projectCreateTool() -> Tool {
        Tool(
            name: "project_create",
            description:
                "Create and open a new .arclight project folder. For a new film, guide(\"story,world\") works before project creation.",
            schema: schema(
                [
                    "path": prop("string"),
                    "name": prop("string"),
                    "size": prop("array", "[w,h] (1920,1080)", extra: ["items": ["type": "integer"]]),
                    "fps": prop("number"),
                    "start": prop("string", nil, extra: ["enum": ["motion", "thumbnail"]]),
                ], required: ["path"])
        ) { [unowned self] a in
            let url = URL(expandingPath: try a.str("path"))
            if FileManager.default.fileExists(atPath: url.appendingPathComponent(ProjectLayout.projectFile).path) {
                throw ToolError("a project already exists there — use project_open")
            }
            let size = try a["size"].map(MCPServer.canvasSize)
            let fps = try a["fps"].map(MCPServer.frameRate)
            let start = a["start"]?.string
            if let start, !["motion", "thumbnail"].contains(start) {
                throw ToolError("start must be motion or thumbnail")
            }
            let s = try ProjectStore.create(
                at: url, name: a["name"]?.string ?? url.deletingPathExtension().lastPathComponent)
            var p = s.project
            if let size { p.size = size }
            if let fps { p.fps = fps }
            p.workspace = start
            try s.update(project: p)
            store = s
            return text(projectSummary(s))
        }
    }

    private func projectOpenTool() -> Tool {
        Tool(
            name: "project_open",
            description: "Open an existing .arclight project folder.",
            schema: schema(["path": prop("string")], required: ["path"]), readOnly: true
        ) { [unowned self] a in
            let s = try ProjectStore(url: URL(expandingPath: try a.str("path")))
            store = s
            return text(projectSummary(s))
        }
    }

    private func projectGetTool() -> Tool {
        Tool(
            name: "project_get",
            description: "Return open project size, fps, theme tokens, and scene list.",
            schema: schema([:]), readOnly: true
        ) { [unowned self] _ in text(projectSummary(try requireStore())) }
    }

    private func projectUpdateTool() -> Tool {
        Tool(
            name: "project_update",
            description:
                "Update project properties. soundtrack replaces all joined-export stems. audioDirection records confirmed sound preferences.",
            schema: schema([
                "soundtrack": prop(
                    "array", "Absolute timeline AudioRefs with role voice/music/ambience/sfx. [] clears.",
                    extra: ["items": ["type": "object"]]),
                "soundTail": prop("number", "Carry clip tails across cuts (0…10 seconds)"),
                "audioDirection": prop(
                    "object",
                    "Replace confirmed preferences {mode: spots|soundscape, music: effects|pulse|score, character: natural|tactile|stylized, space: close|room|wide, perspective: subject|observer|shift, intensity: sparse|balanced|full, externalMusic:bool, externalVoice:bool, notes:string}. Preserve unrelated choices. {} clears."
                ),
                "name": prop("string"),
                "size": prop("array", "[w,h]", extra: ["items": ["type": "integer"]]),
                "fps": prop("number"),
            ])
        ) { [unowned self] a in
            let s = try requireStore()
            var p = s.project
            if let n = a["name"]?.string, !n.isEmpty { p.name = n }
            if let size = a["size"] { p.size = try MCPServer.canvasSize(size) }
            if let f = a["fps"] { p.fps = try MCPServer.frameRate(f) }
            if let raw = a["soundtrack"] {
                let tracks = try raw.decoded(as: [AudioRef].self)
                p.soundtrack = tracks.isEmpty ? nil : tracks
                if tracks.isEmpty && a["soundTail"] == nil { p.soundTail = nil }
            }
            if let tail = a["soundTail"] { p.soundTail = try tail.decoded(as: Double.self) }
            if let direction = a["audioDirection"] {
                guard let fields = direction.object,
                    Set(fields.keys).isSubset(of: [
                        "mode", "music", "character", "space", "perspective", "intensity", "notes", "externalVoice",
                        "externalMusic",
                    ])
                else {
                    throw ToolError("Unknown audioDirection preference")
                }
                p.audioDirection =
                    fields.values.allSatisfy { $0 == .null } ? nil : try direction.decoded(as: AudioDirection.self)
            }
            try p.validateSoundtrack()
            for clip in p.soundtrack ?? [] where a["soundtrack"] != nil {
                let url = s.assetsURL.appendingPathComponent(clip.src)
                guard PathGuard.isInside(url, root: s.url), PathGuard.isInside(url, root: s.assetsURL),
                    FileManager.default.fileExists(atPath: url.path)
                else { throw ToolError("Missing soundtrack asset: " + clip.src) }
            }
            try s.update(project: p)
            return text(projectSummary(s))
        }
    }

    private func themeSetTool() -> Tool {
        Tool(
            name: "theme_set",
            description: "Merge $token values into the project theme (null removes a token).",
            schema: schema(
                ["tokens": prop("object", "{\"fg\":\"#F2EFE6\"}")],
                required: ["tokens"])
        ) { [unowned self] a in
            let s = try requireStore()
            guard let tokens = a["tokens"]?.object else { throw ToolError("tokens must be an object") }
            var p = s.project
            for (k, v) in tokens { if v == .null { p.theme[k] = nil } else { p.theme[k] = v } }
            try s.update(project: p)
            return text("theme: " + compactJSON(p.theme))
        }
    }

    private func fontListTool() -> Tool {
        Tool(
            name: "font_list",
            description: "List installed PostScript font names.",
            schema: schema([
                "query": prop("string"),
                "cyrillic": prop("boolean"),
            ]), readOnly: true
        ) { a in
            let names = Fonts.list(query: a["query"]?.string, cyrillic: a["cyrillic"]?.bool ?? false)
            let shown = names.prefix(150)
            return text(
                shown.joined(separator: "\n")
                    + (names.count > shown.count ? "\n… \(names.count - shown.count) more; narrow the query" : ""))
        }
    }
}
