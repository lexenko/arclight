import ArclightCore
import Foundation

extension MCPServer {
    func chatChoiceTool() -> Tool {
        let def = ChatChoice.tool
        return Tool(
            name: ChatChoice.toolName, description: def["description"]?.string ?? "",
            schema: def["input_schema"] ?? schema([:]), readOnly: true
        ) { args in
            do {
                _ = try ChatChoice.parse(id: "check", input: args)
            } catch {
                throw ToolError("\(error)")
            }
            return text(
                "Shown to the user as a card in the chat. Stop now: end your turn without more tools or text. Their answer arrives as the next message."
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
