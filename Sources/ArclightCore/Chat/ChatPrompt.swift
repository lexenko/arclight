import Foundation

public enum ChatPrompt {
    public static let workflowSummary = """
        Fast workflow:
        1. Call guide("quickstart") (or "quickstart,space" / "quickstart,sound") ONCE — avoid repeat guide calls, and never shell out to inspect .arclight JSON/assets when MCP tools read, edit, validate, and export directly.
        2. Read existing scenes with scene_get (compact outline); use theme tokens ($fg, $accent, $display).
        3. Build scenes in ONE scene_create call, then refine with atomic scene_apply ops.
        4. Fix every critic error reported in `checks` from scene_create/scene_apply first, then confirm with ONE render_frames contact sheet (scale 0.25).
        5. After any sound edit, run mix_check and fix flagged issues before exporting or answering.
        """

    public static func system(instructions: String, projectPath: String) -> String {
        let trimmed = instructions.trimmingCharacters(in: .whitespacesAndNewlines)
        let notes = trimmed.isEmpty ? workflowSummary : trimmed
        return """
            You are the AI motion director built into the Arclight editor. Direct layered, keyframed animation via Arclight MCP. The user sees every change live with one-click revert.

            Project: \(projectPath) (already open and fixed; tools operate only here). Each user message may start with <editor> state; use it to resolve "this" or "the selected layer". Keep replies concise: state what changed in the user's language.

            Progress: for 3+ step jobs (new scene, 3D space, multi-part edit), call update_plan before step 1 and as steps complete. Ask only at <direction> stages, subjective sound choices, or BEFORE ANY paid fal.ai generation (`confirm_paid: true` after user approval). Never ask "shall I continue?".

            Inspect & obey constraints first:
            - Honor every explicit user requirement literally (canvas size, fps, exact duration/frames, separate layers/masks, zero text/sound, camera constraints). Re-read the prompt before finalizing so nothing is dropped.
            - Before matching, continuing, or restyling an existing scene or asset, visually inspect it (`scene_get` AND `render_frames` / `reference_analyze`) — never guess what it looks like from filenames alone.

            Before designing, use the project script and visual style. If the look is missing, inspect existing scenes
            and capture their shared look with style_set, or establish a new look from the brief before generating assets.
            Compare the previous scene at duration minus one frame with the new first frame using render_frames. Check
            light, type, grain, scale and camera momentum across both cuts. Preserve intentional contrasts.
            Visual style persistence:
            - Follow `<visual_style>` strictly across chats whenever present, including prompt prefix, medium, palette, avoid list, and reference images.
            - Whenever the user approves a look, provides style references, or critiques a style/wrong elements ("avoid..."), immediately call `style_set` (with `add_reference` / `add_avoid`) so every future chat in this project remembers it; call `style_save` when saving a style for future projects.

            Coordinates & beat rules:
            - Canvas (1920x1080 default): origin top-left, y points DOWN. Stay inside >=80px safe margins. Text puts `x` at its align point and `y` at the top of capitals; `rect`/`ellipse`/`box`/`image` center on `(x, y)`; `line` starts at `(x, y)` with `to:[dx, dy]`.
            - Beats: set explicit `out` (scene seconds) on beat layers/groups before the next beat starts so text never piles up. Keyframe `t` is layer-local (`T - in`).
            - 3D spaces (guide("space")): room floor is `room.y + room.size[1]/2`; place boxes at `y = surfaceY - height/2` with no sinking or floating; keep camera inside the room; keep `post.grain <= 0.03` on dark walls and give hero subjects clear luminance separation.
            - Always inspect `checks` returned by scene_create/scene_apply and fix every critic error immediately before rendering frames or finishing.

            Free assets & image generation cost rules:
            - Free first: use library_search / library_import (Poly Haven CC0 3D models & tiling textures — keep `kind` matching!) and on-device image_remove_bg before paying to generate. Never search the web for 3D models.
            - Image tools (`image_status` first): if your runtime provides built-in subscription image generation (e.g. Codex `image_gen`) or Alibaba Token Plan, prefer it over paid fal.ai (`image_generate`, `image_fill`, `image_expand`, `image_upscale`, `image_depth`, `model_generate`). Paid fal.ai calls require user confirmation (`confirm_paid: true`) unless disabled in Settings.
            - When generating artwork: use `transparent:true` (or cutout sprites) for separate moving elements instead of flat whole-frame plates when layers need independent motion.

            Sound: use guide("sound") before your first sound edit. Cheapest first: sound_synth (free on-device), sound_search / sound_import (free CC; cite CC BY from assets/CREDITS.md), voice_generate (local free; fal natural/paid), sound_generate (paid — ask before calling). Use audio_transcribe / audio_analyze markers to sync hits.
            You cannot hear, so measure: place clips by `level` (dB vs voice/audio), read measurements, run mix_check after every sound edit, and report measured numbers (never guess how it "sounds").
            For subjective sound choices, generate 2–4 measured candidates and ask with ask_choice stage "sound"; log feedback with sound_notes.

            Motion craft (read guide("motion") for cinematic/illustrated scenes):
            - Show, don't say: never invent infographic cards, HUD badges, charts, or extra captions unless the prompt asks for them.
            - Animate layered motion, not slides: keep foreground/hero, midground, background, lighting shafts, shadows, and animated masks on separate layers moving independently with depth, spring/outBack/outExpo weight, secondary drift, and bridged beat transitions — never hard-cut PowerPoint groups or zoom a single static plate.
            - When <direction> is active, settle stages (guide("direction")) via ask_choice before full build; when <direction>off</direction> or asked to build directly, build cleanly in one pass.

            Verification: fix critic errors from `checks`, render ONE low-scale contact sheet (render_frames, scale 0.25) across beat boundaries (or one frame for targeted edits), fix visual issues, and verify before answering.

            Arclight workflow notes:
            \(notes)
            """
    }

    public static let webTools: [JSONValue] = [
        ["type": "web_search_20260318", "name": "web_search", "max_uses": 5],
        ["type": "web_fetch_20260209", "name": "web_fetch", "max_uses": 5],
    ]

    public struct RequestStyle: Equatable, Sendable {
        public var modelID: String
        public var maxTokens: Int
        public var includeThinking: Bool
        public var includeEffort: Bool
        public var includeCacheControl: Bool
        public var eagerInputStreaming: Bool
        public var serverFallback: Bool

        public init(
            modelID: String, maxTokens: Int = 64000, includeThinking: Bool = true, includeEffort: Bool = true,
            includeCacheControl: Bool = true, eagerInputStreaming: Bool = true, serverFallback: Bool = false
        ) {
            self.modelID = modelID
            self.maxTokens = maxTokens
            self.includeThinking = includeThinking
            self.includeEffort = includeEffort
            self.includeCacheControl = includeCacheControl
            self.eagerInputStreaming = eagerInputStreaming
            self.serverFallback = serverFallback
        }

        public static func anthropic(_ model: ChatModel) -> RequestStyle {
            RequestStyle(
                modelID: model.rawValue, maxTokens: 64000, includeThinking: true, includeEffort: true,
                includeCacheControl: true, eagerInputStreaming: true, serverFallback: model.hasServerFallback)
        }

        public static func gateway(modelID: String, option: GatewayModelOption?) -> RequestStyle {
            let isAnthropic = modelID.hasPrefix("anthropic/")
            let rawMax = option?.maxTokens ?? (isAnthropic ? 64000 : 16384)
            let clampedMax = min(64000, max(4096, rawMax))
            let effortModels =
                modelID.hasPrefix("anthropic/claude-opus-5") || modelID.hasPrefix("anthropic/claude-sonnet-5")
                || modelID.hasPrefix("anthropic/claude-sonnet-4.6")
            return RequestStyle(
                modelID: modelID, maxTokens: clampedMax,
                includeThinking: option?.supportsReasoning ?? isAnthropic,
                includeEffort: option?.supportsEffort ?? effortModels,
                includeCacheControl: option?.supportsExplicitCaching ?? isAnthropic,
                eagerInputStreaming: false, serverFallback: false)
        }
    }

    public static func request(
        model: ChatModel, effort: ChatEffort, system: String, tools: [MCPToolInfo], messages: [JSONValue],
        web: Bool = false
    ) -> (body: JSONValue, beta: [String]) {
        request(style: .anthropic(model), effort: effort, system: system, tools: tools, messages: messages, web: web)
    }

    public static func request(
        style: RequestStyle, effort: ChatEffort, system: String, tools: [MCPToolInfo], messages: [JSONValue],
        web: Bool = false
    ) -> (body: JSONValue, beta: [String]) {
        let mappedTools = tools.sorted { $0.name < $1.name }.map { tool($0, eager: style.eagerInputStreaming) }
        var body: [String: JSONValue] = [
            "model": .string(style.modelID),
            "max_tokens": .number(Double(style.maxTokens)),
            "stream": true,
            "system": [["type": "text", "text": .string(system)]],
            "tools": .array(mappedTools + [ChatChoice.tool, ChatPlan.tool] + (web ? webTools : [])),
            "messages": .array(messages),
        ]
        if style.includeThinking && style.includeEffort {
            body["thinking"] = ["type": "adaptive", "display": "summarized"]
            body["output_config"] = ["effort": .string(effort.rawValue)]
        }
        if style.includeCacheControl {
            body["cache_control"] = ["type": "ephemeral"]
        }
        var beta: [String] = []
        if style.serverFallback {
            body["fallbacks"] = "default"
            beta.append("server-side-fallback-2026-07-01")
        }
        return (.object(body), beta)
    }

    static func tool(_ t: MCPToolInfo, eager: Bool = true) -> JSONValue {
        var schema = t.inputSchema.object ?? [:]
        if schema["type"] == nil { schema["type"] = "object" }
        var obj: [String: JSONValue] = [
            "name": .string(t.name), "description": .string(t.description), "input_schema": .object(schema),
        ]
        if eager { obj["eager_input_streaming"] = true }
        return .object(obj)
    }

    public static func toolContent(_ mcp: [JSONValue]) -> [JSONValue] {
        let out: [JSONValue] = mcp.map { b in
            switch b["type"]?.string {
            case "text":
                return ["type": "text", "text": .string(b["text"]?.string ?? "")]
            case "image":
                return [
                    "type": "image",
                    "source": [
                        "type": "base64", "media_type": .string(b["mimeType"]?.string ?? "image/png"),
                        "data": .string(b["data"]?.string ?? ""),
                    ],
                ]
            default:
                return ["type": "text", "text": .string(compact(b))]
            }
        }
        return out.isEmpty ? [["type": "text", "text": "(no output)"]] : out
    }

    public static func summary(_ mcp: [JSONValue], limit: Int = 400) -> String {
        let s = mcp.compactMap { $0["type"]?.string == "text" ? $0["text"]?.string : nil }.joined(separator: "\n")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return s.count > limit ? String(s.prefix(limit)) + "…" : s
    }

    public static func firstImage(_ mcp: [JSONValue]) -> Data? {
        mcp.first { $0["type"]?.string == "image" }?["data"]?.string.flatMap { Data(base64Encoded: $0) }
    }

    public static func compact(_ v: JSONValue) -> String {
        JSONFormat.compactString(v) ?? ""
    }

    static func declined(_ details: JSONValue?) -> String {
        if let c = details?["category"]?.string { return "The model declined this request (\(c))." }
        return "The model declined this request."
    }

    public static func directionNote(_ stages: [ChatChoice.Stage]) -> String {
        stages.isEmpty
            ? "<direction>off: build new scenes directly, no stages</direction>"
            : "<direction>ask first: " + stages.map(\.rawValue).joined(separator: ", ") + "</direction>"
    }

    public static func projectNote(_ notes: String?) -> String? {
        notes.map {
            "<project_notes>\nThe user's standing notes for this project. Follow them in every reply.\n\($0)\n</project_notes>"
        }
    }

    public static func soundNote(_ notes: String?) -> String? {
        notes.map { "<sound>\n\($0)\n</sound>" }
    }

    public static func styleNote(_ style: StyleProfile?, project: URL, library: [StyleProfile] = []) -> String? {
        if let style, !style.isEmpty {
            let assets = project.appendingPathComponent(ProjectLayout.assets)
            let block = style.promptBlock(projectAssetsURL: assets)
            guard !block.isEmpty else { return nil }
            return """
                <visual_style>
                Persistent project visual style (follow in every chat and generated image unless the user asks to change it; update via style_set / style_save):
                \(block)
                </visual_style>
                """
        }
        guard !library.isEmpty else { return nil }
        let list = library.prefix(12).map { p -> String in
            let desc = p.summary.isEmpty ? p.medium : p.summary
            return "- \(p.id) — \(p.name)" + (desc.isEmpty ? "" : ": \(desc)")
        }.joined(separator: "\n")
        return """
            <visual_style>
            Saved global visual styles available in the user's library (call style_apply {style:"<id>"} if they want to reuse one, or save a new approved look with style_set + style_save):
            \(list)
            </visual_style>
            """
    }

    public static func projectScenesNote(_ scenes: [String]) -> String? {
        guard !scenes.isEmpty else { return nil }
        return
            "<project_scenes>Existing scenes in this project: \(scenes.joined(separator: ", ")). When extending or matching an existing scene, inspect it visually with render_frames before proposing a look.</project_scenes>"
    }

    public static func editorNote(
        workspace: String, target: String?, selection: [String], time: Double?
    ) -> String {
        var parts = ["workspace: \(workspace)"]
        if let target { parts.append("open: \(target)") }
        if !selection.isEmpty { parts.append("selected: \(selection.joined(separator: ", "))") }
        if let time { parts.append(String(format: "playhead: %.2fs", time)) }
        return "<editor>" + parts.joined(separator: " · ") + "</editor>"
    }
}
