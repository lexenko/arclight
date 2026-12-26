import Foundation

@testable import ArclightCore
@testable import ArclightMCP

extension MCPServer {
    /// Exercise the registered handler, including its project and approval policy.
    func runTool(_ name: String, _ arguments: [String: JSONValue] = [:]) throws -> [JSONValue] {
        guard let tool = tools.first(where: { $0.name == name }) else { throw ToolError("no tool \(name)") }
        return try tool.run(arguments)
    }

    @discardableResult func toolText(_ name: String, _ arguments: [String: JSONValue] = [:]) throws -> String {
        try runTool(name, arguments).compactMap { $0["text"]?.string }.joined(separator: "\n")
    }
}
