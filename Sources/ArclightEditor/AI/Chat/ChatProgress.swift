import ArclightCore
import SwiftUI

enum ChatToolNames {
    static let names: [String: (doing: String, done: String)] = [
        "exec": ("Running a Codex tool", "Ran a Codex tool"),
        "web_search": ("Searching the web", "Searched the web"),
        "read_page": ("Reading a web page", "Read a web page"),
        "review_cut": ("Checking the edit and mix", "Checked the edit and mix"),
        "web_fetch": ("Reading a web page", "Read a web page"),
        "code_execution": ("Sorting the search results", "Sorted the search results"),
        "library_search": ("Looking in the free asset library", "Looked in the free asset library"),
        "library_import": ("Importing a free asset", "Imported a free asset"),
        "image_generate": ("Generating an image", "Generated an image"),
        "image_fill": ("Repainting an area", "Repainted an area"),
        "image_expand": ("Extending a picture", "Extended a picture"),
        "image_upscale": ("Upscaling a picture", "Upscaled a picture"),
        "image_remove_bg": ("Cutting out the subject", "Cut out the subject"),
        "image_depth": ("Making a depth map", "Made a depth map"),
        "image_select_subject": ("Finding the subject", "Found the subject"),
        "image_status": ("Checking the AI models", "Checked the AI models"),
        "model_generate": ("Making a 3D model (1–2 min)", "Made a 3D model"),
        "scene_create": ("Building the scene", "Built the scene"),
        "scene_apply": ("Editing the scene", "Edited the scene"),
        "scene_refit": ("Fitting the scene", "Checked the refit"),
        "layout_check": ("Checking every frame", "Checked the layout"),
        "scene_get": ("Reading the scene", "Read the scene"),
        "scene_delete": ("Deleting a scene", "Deleted a scene"),
        "visual_review": ("Reviewing the artwork independently", "Reviewed the artwork"),
        "render_frames": ("Rendering frames to check", "Checked the frames"),
        "thumbnail_create": ("Building the thumbnail", "Built the thumbnail"),
        "thumbnail_apply": ("Editing the thumbnail", "Edited the thumbnail"),
        "thumbnail_render": ("Rendering the thumbnail", "Checked the thumbnail"),
        "thumbnail_variants": ("Making variants", "Made variants"),
        "export": ("Exporting", "Exported"),
        "guide": ("Reading the guide", "Read the guide"),
        "project_get": ("Reading the project", "Read the project"),
        "editor_state": ("Looking at the editor", "Looked at the editor"),
        "reference_analyze": ("Studying the reference", "Studied the reference"),
        "asset_list": ("Checking project assets", "Checked project assets"),
        "asset_import": ("Importing a file", "Imported a file"),
        "theme_set": ("Setting the theme", "Set the theme"),
        "theme_apply": ("Applying the theme", "Applied the theme"),
        "project_check": ("Checking the project", "Checked the project"),
        "project_create": ("Creating the project", "Created the project"),
        "project_open": ("Opening the project", "Opened the project"),
        "project_update": ("Updating the project", "Updated the project"),
        "audio_listen": ("Preparing audio for the model", "Sent audio to the model"),
        "audio_analyze": ("Analyzing the audio", "Analyzed the audio"),
        "audio_transcribe": ("Transcribing the voice", "Transcribed the voice"),
        "mix_check": ("Checking the mix", "Checked the mix"),
        "sound_search": ("Looking for sounds", "Looked for sounds"),
        "sound_fit": ("Fitting sound to motion", "Fitted sound to motion"),
        "sound_import": ("Importing a sound", "Imported a sound"),
        "sound_sketch": ("Comparing sound sketches", "Compared sound sketches"),
        "sound_phrase": ("Scoring the movement", "Scored the movement"),
        "sound_score": ("Arranging the score", "Arranged the score"),
        "sound_morph": ("Turning a sound into harmony", "Shaped a musical motif"),
        "sound_bridge": ("Linking sound across a cut", "Linked sound across a cut"),
        "sound_synth": ("Synthesizing a sound", "Synthesized a sound"),
        "sound_generate": ("Generating a sound", "Generated a sound"),
        "sound_notes": ("Writing sound notes", "Wrote sound notes"),
        "voice_generate": ("Recording a voice line", "Recorded a voice line"),
        "frame_extract": ("Taking frames from a video", "Took frames from a video"),
        "history": ("Reading the history", "Read the history"),
        "note_list": ("Reading your notes", "Read your notes"),
        "note_resolve": ("Answering a note", "Answered a note"),
        "template_list": ("Looking at templates", "Looked at templates"),
        "template_instantiate": ("Starting from a template", "Started from a template"),
        "template_save": ("Saving a template", "Saved a template"),
        "symbol_list": ("Looking at symbols", "Looked at symbols"),
        "symbol_save": ("Saving a symbol", "Saved a symbol"),
        "editor_frame": ("Framing the editor", "Captured the editor"),
        "asset_write": ("Writing an asset", "Wrote an asset"),
        "font_list": ("Looking at fonts", "Looked at fonts"),
        "reference_add": ("Adding a reference", "Added a reference"),
        "theme_presets": ("Looking at themes", "Looked at themes"),
        "theme_preset_save": ("Saving a theme", "Saved a theme"),
        "style_get": ("Reading the visual style", "Read the visual style"),
        "style_set": ("Saving the visual style", "Saved the visual style"),
        "style_presets": ("Browsing saved styles", "Listed saved styles"),
        "style_apply": ("Applying the visual style", "Applied the visual style"),
        "style_save": ("Saving style to library", "Saved style to library"),
        "style_delete": ("Removing a saved style", "Removed a saved style"),
        "thumbnail_get": ("Reading the thumbnail", "Read the thumbnail"),
        "thumbnail_list": ("Looking at thumbnails", "Looked at thumbnails"),
        "thumbnail_delete": ("Deleting a thumbnail", "Deleted a thumbnail"),
        "update_plan": ("Planning", "Updated the plan"),
        "ask_choice": ("Preparing options", "Offered options"),
        "tool_describe": ("Checking tools", "Checked tools"),
        "todo": ("Updating checklist", "Updated checklist"),
        "terminal": ("Running command", "Ran command"),
        "read_file": ("Reading file", "Read file"),
        "write_file": ("Writing file", "Wrote file"),
        "patch": ("Editing file", "Edited file"),
        "search_files": ("Searching files", "Searched files"),
        "vision_analyze": ("Inspecting image", "Inspected image"),
        "skill_manage": ("Using a skill", "Used a skill"),
        "skill_view": ("Reading a skill", "Read a skill"),
        "execute_code": ("Running script", "Ran script"),
        "web_extract": ("Reading web page", "Read web page"),
        "memory": ("Checking memory", "Checked memory"),
        "session_search": ("Searching history", "Searched history"),
        "delegate_task": ("Running subtask", "Finished subtask"),
    ]

    enum Origin { case skill, editor, other }

    static func origin(_ item: ChatItem) -> Origin {
        let raw = (item.tool ?? "").lowercased()
        if raw.hasPrefix("mcp__") && plain(raw) == raw { return .other }
        let tool = plain(raw)
        if ["read_file", "read", "terminal", "bash", "skill", "skill_manage", "skill_view"].contains(tool),
            let input = item.input,
            let fields = (try? JSONDecoder().decode(JSONValue.self, from: Data(input.utf8)))?.object
        {
            for key in ["path", "file_path", "command", "name", "skill", "skill_name"] {
                guard let value = fields[key]?.string?.lowercased() else { continue }
                if value.contains("arclight/skill.md")
                    || (tool.hasPrefix("skill") && (value == "arclight" || value.hasPrefix("arclight-")))
                {
                    return .skill
                }
            }
        }
        if plain(raw) != raw { return .editor }
        if ["project_decision", "script_get", "script_set", "script_import"].contains(tool) { return .editor }
        guard names[tool] != nil else { return .other }
        switch tool {
        case "exec", "web_search", "web_fetch", "code_execution", "update_plan", "ask_choice", "tool_describe", "todo",
            "terminal", "read_file", "write_file", "patch", "search_files", "vision_analyze", "skill_manage",
            "skill_view", "execute_code", "web_extract", "memory", "session_search", "delegate_task":
            return .other
        default: return .editor
        }
    }

    static func action(_ item: ChatItem, live: Bool) -> String {
        if live, let progress = StudioProgress.progress(item) { return progress }
        if plain(item.tool ?? "") == "guide" {
            let data = Data((item.input ?? "").utf8)
            let topics =
                (try? JSONDecoder().decode(JSONValue.self, from: data))?["topic"]?.string?.split(separator: ",") ?? []
            let subject: String
            switch topics.first {
            case "world", "art_direction": subject = "creative direction"
            case "product": subject = "product staging"
            case "sound", "scoring", "sound-brief": subject = "sound and scoring"
            case "scene", "ops", "common", "shape": subject = "scene editing"
            case "effects", "space": subject = "lighting and effects"
            case "quickstart": subject = "project setup"
            default: subject = "available tools"
            }
            return (live ? "Checking " : "Checked ") + subject
        }
        if live, item.tool == "visual_review", let step = item.input {
            return "Reviewing " + step
        }
        if origin(item) == .skill { return live ? "Reading Arclight skill" : "Read Arclight skill" }
        return live ? doing(item.tool ?? "") : done(item.tool ?? "")
    }

    static func doing(_ tool: String) -> String {
        let t = plain(tool)
        return names[t]?.doing ?? t.replacingOccurrences(of: "_", with: " ").capitalizedFirst
    }

    static func done(_ tool: String) -> String {
        let t = plain(tool)
        return names[t]?.done ?? t.replacingOccurrences(of: "_", with: " ").capitalizedFirst
    }

    static func detail(tool: String, input: String?) -> String? {
        guard let input = input?.trimmingCharacters(in: .whitespacesAndNewlines),
            !input.isEmpty, input != "{}", let data = input.data(using: .utf8),
            let obj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
        else { return nil }
        for key in ["scene", "thumbnail", "id", "name", "prompt", "query", "path", "command", "title", "goal"] {
            if let s = obj[key] as? String {
                let clean = s.replacingOccurrences(of: "\n", with: " ").trimmingCharacters(in: .whitespaces)
                if !clean.isEmpty {
                    return clean.count > 44 ? String(clean.prefix(43)) + "…" : clean
                }
            }
        }
        return nil
    }

    static func plain(_ tool: String) -> String { ChatToolPrefix.strip(tool) }
}

extension String {
    var capitalizedFirst: String { prefix(1).uppercased() + dropFirst() }
}

struct ChatProgress: View {
    let chat: ChatController
    @Environment(\.chatVisible) private var chatVisible
    @State private var open = false

    var body: some View {
        let plan = chat.transcript.plan
        let activity = chat.activity
        if plan != nil || activity != nil {
            VStack(alignment: .leading, spacing: 0) {
                if let plan { planView(plan, activity: activity) } else if let activity { live(activity) }
            }
            .padding(.horizontal, 12).padding(.vertical, 8)
            .background(UI.raised.opacity(0.6))
            .overlay(alignment: .bottom) { Hairline() }
            .transition(.opacity)
        }
    }

    private func live(_ activity: String) -> some View {
        HStack(spacing: 7) {
            ProgressView().controlSize(.mini)
            Text(activity + "…").font(UI.small).foregroundStyle(UI.label2).lineLimit(1)
            Spacer(minLength: 4)
            if let tps = chat.liveTokensPerSecond {
                speedLabel(tps)
            }
        }
    }

    private func speedLabel(_ tps: Double) -> some View {
        Text("≈" + ChatTurnFooter.speed(tps)).font(.system(size: 10.5).monospacedDigit())
            .foregroundStyle(UI.dim).fixedSize()
            .help("Estimated from recent streamed text. Pauses and tools are excluded.")
    }

    private func planView(_ plan: ChatPlan, activity: String?) -> some View {
        Button {
            open.toggle()
        } label: {
            if plan.isComplete {
                HStack(spacing: 6) {
                    Image(systemName: "checkmark.circle.fill").font(.system(size: 10)).foregroundStyle(UI.success)
                    Text(plan.goal.isEmpty ? "Plan" : plan.goal).font(UI.small.weight(.medium))
                        .foregroundStyle(UI.label2).lineLimit(1)
                    Spacer(minLength: 4)
                    Text("Done").font(UI.small).foregroundStyle(UI.faint)
                    Image(systemName: "chevron.down").font(.system(size: 8, weight: .bold)).foregroundStyle(
                        UI.faint
                    )
                    .rotationEffect(.degrees(open ? 180 : 0))
                }
                .contentShape(Rectangle())
            } else {
                VStack(alignment: .leading, spacing: 5) {
                    HStack(spacing: 6) {
                        Text(plan.goal.isEmpty ? "Plan" : plan.goal).font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(UI.text).lineLimit(1)
                        Spacer(minLength: 4)
                        Text(counter(plan)).font(UI.small).foregroundStyle(UI.dim).monospacedDigit()
                        Image(systemName: "chevron.down").font(.system(size: 8, weight: .bold)).foregroundStyle(
                            UI.dim
                        )
                        .rotationEffect(.degrees(open ? 180 : 0))
                    }
                    bar(plan)
                    HStack(spacing: 6) {
                        statusIcon(plan, activity: activity)
                        Text(statusLine(plan, activity: activity)).font(UI.small).foregroundStyle(UI.label2)
                            .lineLimit(1).truncationMode(.tail)
                        Spacer(minLength: 0)
                        if chat.running, let tps = chat.liveTokensPerSecond {
                            speedLabel(tps)
                        }
                    }
                }
                .contentShape(Rectangle())
            }
        }
        .buttonStyle(.plain).cursor(.pointingHand).help(open ? "Hide the steps" : "Show all steps")
        .accessibilityValue(open ? "Expanded" : "Collapsed")
        // Keep the transcript viewport and its scroll anchor fixed while inspecting the plan.
        .fastPopover(isPresented: $open, edge: .bottom, align: .center, gap: 8) {
            ViewThatFits(in: .vertical) {
                steps(plan).fixedSize(horizontal: false, vertical: true)
                ScrollView { steps(plan) }.frame(height: 320)
            }
            .frame(maxHeight: 320).fixedSize(horizontal: false, vertical: true)
            .popoverChrome(width: 320)
        }
        .onChange(of: chatVisible) { _, visible in if !visible { open = false } }
        .onDisappear { open = false }
    }

    private func steps(_ plan: ChatPlan) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(Array(plan.steps.enumerated()), id: \.offset) { _, step in row(step) }
        }
    }

    private func counter(_ plan: ChatPlan) -> String {
        if plan.isComplete { return "Done" }
        let n = (plan.activeIndex ?? plan.doneCount) + 1
        return "Step \(min(n, plan.steps.count)) of \(plan.steps.count)"
    }

    private func statusLine(_ plan: ChatPlan, activity: String?) -> String {
        if !chat.running, let hold = chat.transcript.pendingReview { return hold.title }
        if plan.isComplete { return "All \(plan.steps.count) steps done" }
        if chat.waitingForChoice || (plan.waiting && !chat.running) { return "Waiting for your answer below" }
        if open { return chat.running ? activity ?? "Working" : "Paused" }
        let step = plan.current?.title ?? ""
        if chat.running, !step.isEmpty, let activity, ["Working", "Thinking", "Writing"].contains(activity) {
            return step
        }
        if let activity, chat.running { return step.isEmpty ? activity : "\(step) — \(activity.lowercased())" }
        if !chat.running { return step.isEmpty ? "Paused" : "Next: \(step)" }
        return step
    }

    @ViewBuilder private func statusIcon(_ plan: ChatPlan, activity: String?) -> some View {
        if !chat.running, chat.transcript.pendingReview != nil {
            Image(systemName: "exclamationmark.circle").font(.system(size: 10)).foregroundStyle(UI.warning)
        } else if plan.isComplete {
            Image(systemName: "checkmark.circle.fill").font(.system(size: 10)).foregroundStyle(UI.success)
        } else if chat.waitingForChoice || (plan.waiting && !chat.running) {
            Image(systemName: "hand.raised.fill").font(.system(size: 9)).foregroundStyle(UI.warning)
        } else if chat.running {
            ProgressView().controlSize(.mini).frame(width: 10, height: 10)
        } else {
            Image(systemName: "pause.circle").font(.system(size: 10)).foregroundStyle(UI.dim)
        }
    }

    private func bar(_ plan: ChatPlan) -> some View {
        GeometryReader { g in
            ZStack(alignment: .leading) {
                Capsule().fill(UI.border)
                Capsule().fill(plan.isComplete ? UI.success : UI.ai)
                    .frame(width: max(4, g.size.width * plan.fraction))
                    .animation(Motion.snappy, value: plan.fraction)
            }
        }
        .frame(height: 4)
    }

    private func row(_ step: ChatPlan.Step) -> some View {
        HStack(alignment: .top, spacing: 7) {
            Group {
                switch step.status {
                case .done: Image(systemName: "checkmark.circle.fill").foregroundStyle(UI.success)
                case .active: Image(systemName: "circle.inset.filled").foregroundStyle(UI.ai)
                case .skipped: Image(systemName: "minus.circle").foregroundStyle(UI.faint)
                case .pending: Image(systemName: "circle").foregroundStyle(UI.faint)
                }
            }
            .font(.system(size: 10)).frame(width: 12, height: 14)
            VStack(alignment: .leading, spacing: 1) {
                Text(step.title).font(UI.small)
                    .foregroundStyle(step.status == .pending || step.status == .skipped ? UI.dim : UI.text)
                    .strikethrough(step.status == .skipped)
                    .fontWeight(step.status == .active ? .semibold : .regular)
                if let n = step.note, !n.isEmpty {
                    Text(n).font(.system(size: 10.5)).foregroundStyle(UI.dim).fixedSize(
                        horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: 0)
        }
    }
}
