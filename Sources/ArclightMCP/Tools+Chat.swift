import ArclightCore
import ArclightPrompts
import Foundation

extension MCPServer {
    func chatChoiceTool() -> Tool {
        let def = ChatChoice.tool
        return Tool(
            name: ChatChoice.toolName, description: def["description"]?.string ?? "",
            schema: def["input_schema"] ?? schema([:]), readOnly: true
        ) { [unowned self] args in
            let choice: ChatChoice
            do { choice = try ChatChoice.parse(id: "check", input: args) } catch { throw ToolError("\(error)") }
            try validatePreviews(choice)
            return text(
                "Submitted to Arclight. Art review may withhold the card. Stop now without more tools or text. Only an explicit choice response counts as an answer."
            )
        }
    }

    private func validatePreviews(_ choice: ChatChoice) throws {
        let visuals = choice.options.compactMap(\.visual)
        guard !visuals.isEmpty else { return }
        let store = try requireStore()
        let expr = try renderer().evaluator.expr
        var stale = Set<String>()
        var comparisons: [Set<UUID>] = []
        for visual in visuals {
            let scene = try store.scene(visual.scene)
            if !visual.loop || choice.stage == .look, let t = visual.times.first(where: { $0 > scene.duration }) {
                throw ToolError("\(scene.id): \(t)s is outside the preview. Pick a time from 0 to \(scene.duration)s.")
            }
            let times = visual.loop ? ChatChoice.Visual.loopTimes(duration: scene.duration) : visual.times
            let missing = Doctor.previewProblems(scene, times: times, in: store, expr: expr)
            if !missing.isEmpty {
                let report = Doctor.report(Array(missing.prefix(6)))
                throw ToolError("Fix missing artwork and render again before asking.\n" + report)
            }
            guard scene.isDraft else { continue }
            let review = currentReview(scene)
            if choice.stage == .look, !visual.loop, times.count == 1, let time = times.first {
                comparisons.append(review?.comparisons(at: time) ?? [])
            }
            if choice.stage == .storyboard || choice.stage == .look {
                if review?.covers(visual.times, together: choice.stage == .storyboard || visual.loop) != true {
                    stale.insert("\(scene.id) at times \(visual.times)")
                }
            } else if review?.inspected == false {
                stale.insert(scene.id)
            }
        }
        // A single sheet must be possible. Keep individual coverage for strips, loops,
        // reused scenes, mixed real/draft cards and sets larger than the rendering budget.
        if comparisons.count == visuals.count, (2...ContactSheet.maxScenes).contains(visuals.count),
            Set(visuals.map(\.scene)).count == visuals.count, let first = comparisons.first,
            comparisons.dropFirst().reduce(first, { $0.intersection($1) }).isEmpty
        {
            throw ToolError(
                "Compare all still Look drafts together after the last edit. Use one render_frames call with shots, one entry per draft with just its proposed time, then ask again."
            )
        }
        if !stale.isEmpty {
            let instruction =
                choice.stage == .storyboard
                ? "Render all proposed times in order on one full render_frames sheet per storyboard"
                : visuals.contains(where: \.loop)
                    ? "Use full render_frames sheets with all three times in order for each moving Look"
                    : "Use full render_frames sheets"
            throw ToolError(
                "\(instruction) to review the latest revision of \(stale.sorted().joined(separator: ", ")), then ask again."
            )
        }
    }

    func chatPlanTool() -> Tool {
        let def = ChatPlan.tool
        return Tool(
            name: ChatPlan.toolName, description: def["description"]?.string ?? "",
            schema: def["input_schema"] ?? schema([:]), readOnly: true
        ) { args in
            do { _ = try ChatPlan.parse(args) } catch { throw ToolError("\(error)") }
            return text(ChatPlan.ack)
        }
    }
}

/// One per connection. The server sees tool calls, not the author's conversation.
/// Offer a reminder only at meaningful boundaries and let the author skip repeats.
struct StudioDirection {
    private var lastPrompt: TimeInterval?
    private var studyScene: String?
    private var suggestedPlayback = false

    mutating func reminder(
        after name: String, args: [String: JSONValue], scene: Scene?, before: Scene? = nil,
        canListen: Bool = false, now: TimeInterval
    ) -> String? {
        if name == ChatPlan.toolName, let plan = try? ChatPlan.parse(args) {
            if lastPrompt == nil {
                studyScene = nil
                suggestedPlayback = false
            }
            lastPrompt = plan.activeIndex == nil ? nil : now
            return nil
        }
        var lines: [String] = []
        if let scene, let prompt = studyPrompt(after: name, scene: scene, before: before, canListen: canListen) {
            lines.append(prompt)
        }
        if let lastPrompt, now - lastPrompt >= 45,
            [
                "asset_write", "scene_create", "scene_apply", "render_frames", "sound_phrase", "sound_score",
                "sound_import", "sound_sketch", "audio_listen", "image_generate", "mix_check", "review_cut",
            ].contains(name)
        {
            self.lastPrompt = now
            lines.append(Prompt.text("Runtime/Orchestration/studio-progress"))
        }
        return lines.isEmpty ? nil : lines.joined(separator: "\n")
    }

    // On a new scene either medium can arrive first. Never turn a change to
    // existing artwork or an existing mix into a request to direct a film.
    private mutating func studyPrompt(after name: String, scene: Scene, before: Scene?, canListen: Bool) -> String? {
        guard !suggestedPlayback, scene.duration >= 1,
            name == "scene_create" || name == "scene_apply" || MCPServer.soundTools.contains(name)
        else { return nil }
        let picture = scene.nodes.contains { $0.type != "group" }
        let sound = !scene.audibleClips.isEmpty
        if studyScene == nil {
            guard picture || sound, before?.nodes.contains(where: { $0.type != "group" }) != true,
                before?.audio == nil, before?.sounds?.isEmpty != false
            else { return nil }
            studyScene = scene.id
            if !picture || !sound { return Prompt.text("Runtime/Orchestration/studio-study") }
        }
        guard studyScene == scene.id, picture, sound else { return nil }
        suggestedPlayback = true
        let review = canListen ? "audio_listen with picture:true when permitted" : "mix_check with picture:true"
        return Prompt.text("Runtime/Orchestration/studio-playback", ["review": review])
    }
}
