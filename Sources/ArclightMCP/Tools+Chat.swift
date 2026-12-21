import ArclightCore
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
                "Shown to the user as a card in the chat. Stop now: end your turn without more tools or text. Their answer arrives as the next message."
            )
        }
    }

    private func validatePreviews(_ choice: ChatChoice) throws {
        let visuals = choice.options.compactMap(\.visual)
        guard !visuals.isEmpty else { return }
        let store = try requireStore()
        let expr = try renderer().evaluator.expr
        var stale = Set<String>()
        for visual in visuals {
            let scene = try store.scene(visual.scene)
            if !visual.loop, let t = visual.times.first(where: { $0 > scene.duration }) {
                throw ToolError("\(scene.id): \(t)s is outside the preview. Pick a time from 0 to \(scene.duration)s.")
            }
            let times = visual.loop ? ChatChoice.Visual.loopTimes(duration: scene.duration) : visual.times
            let missing = Doctor.previewProblems(scene, times: times, in: store, expr: expr)
            if !missing.isEmpty {
                let report = Doctor.report(Array(missing.prefix(6)))
                throw ToolError("Fix missing artwork and render again before asking.\n" + report)
            }
            guard scene.isDraft else { continue }
            let review = draftReviews[scene.id]
            if choice.stage == .storyboard || (choice.stage == .look && !visual.loop) {
                if review?.revision != scene.rev || review?.covers(times, together: choice.stage == .storyboard) != true
                {
                    stale.insert("\(scene.id) at times \(times)")
                }
            } else if let review, review.revision != scene.rev || !review.inspected {
                stale.insert(scene.id)
            }
        }
        if !stale.isEmpty {
            let instruction =
                choice.stage == .storyboard
                ? "Render all proposed times in order on one full render_frames sheet per storyboard"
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
