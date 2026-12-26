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

final class ApprovalRecorder: @unchecked Sendable {
    private let lock = NSLock()
    private var stored: [AuthorizationPolicy.Request] = []

    @discardableResult
    func record(_ request: AuthorizationPolicy.Request) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        stored.append(request)
        return true
    }

    var requests: [AuthorizationPolicy.Request] {
        lock.lock()
        defer { lock.unlock() }
        return stored
    }
}
