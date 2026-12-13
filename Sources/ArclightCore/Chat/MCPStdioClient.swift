import Foundation

public protocol MCPTransport: AnyObject, Sendable {
    func start(onLine: @escaping @Sendable (Data) -> Void, onClose: @escaping @Sendable () -> Void) throws
    func send(_ line: Data)
    func close()
}

public struct MCPToolInfo: Equatable, Sendable {
    public var name: String
    public var description: String
    public var inputSchema: JSONValue
}

public enum MCPClientError: Error, CustomStringConvertible {
    case closed
    case server(String)
    public var description: String {
        switch self {
        case .closed: return "the Arclight tool server stopped"
        case .server(let m): return m
        }
    }
}

public final class MCPStdioClient: @unchecked Sendable {
    public private(set) var tools: [MCPToolInfo] = []
    public private(set) var instructions = ""

    private let rpc: JSONRPCClient

    public init(transport: MCPTransport) {
        rpc = JSONRPCClient(
            transport: transport,
            closedError: { MCPClientError.closed },
            serverError: { MCPClientError.server($0) })
        rpc.onCancelRequest = { id, client in
            client.notify(
                "notifications/cancelled",
                ["requestId": .number(Double(id)), "reason": "Stopped by the user"])
        }
    }

    deinit { rpc.close() }

    public func connect(clientName: String, version: String) async throws {
        try rpc.start()
        let r = try await rpc.request(
            "initialize",
            [
                "protocolVersion": "2025-06-18", "capabilities": [:],
                "clientInfo": ["name": .string(clientName), "version": .string(version)],
            ])
        instructions = r["instructions"]?.string ?? ""
        rpc.notify("notifications/initialized")
        let list = try await rpc.request("tools/list", [:])
        tools = (list["tools"]?.array ?? []).compactMap { t in
            guard let name = t["name"]?.string else { return nil }
            return MCPToolInfo(
                name: name, description: t["description"]?.string ?? "",
                inputSchema: t["inputSchema"] ?? ["type": "object", "properties": [:]])
        }
    }

    public func call(
        _ name: String, _ arguments: [String: JSONValue]
    ) async throws -> (
        content: [JSONValue], isError: Bool
    ) {
        let r = try await rpc.request("tools/call", ["name": .string(name), "arguments": .object(arguments)])
        return (r["content"]?.array ?? [], r["isError"]?.bool ?? false)
    }

    public func close() { rpc.close() }
}

public final class ProcessTransport: MCPTransport, @unchecked Sendable {
    private let process = Process()
    private let input = Pipe(), output = Pipe()
    private var buffer = Data()
    private let lock = NSLock()

    public init(executable: URL, arguments: [String], environment: [String: String]? = nil) {
        process.executableURL = executable
        process.arguments = arguments
        if let environment { process.environment = environment }
        process.standardInput = input
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
    }

    public func start(onLine: @escaping @Sendable (Data) -> Void, onClose: @escaping @Sendable () -> Void) throws {
        output.fileHandleForReading.readabilityHandler = { [weak self] h in
            let chunk = h.availableData
            guard let self else { return }
            if chunk.isEmpty {
                h.readabilityHandler = nil
                onClose()
                return
            }
            for line in self.lines(appending: chunk) { onLine(line) }
        }
        process.terminationHandler = { _ in onClose() }
        signal(SIGPIPE, SIG_IGN)
        try process.run()
    }

    private func lines(appending chunk: Data) -> [Data] {
        lock.lock()
        defer { lock.unlock() }
        buffer.append(chunk)
        var out: [Data] = []
        while let nl = buffer.firstIndex(of: 0x0A) {
            let line = buffer[buffer.startIndex..<nl]
            if !line.isEmpty { out.append(Data(line)) }
            buffer.removeSubrange(buffer.startIndex...nl)
        }
        return out
    }

    public func send(_ line: Data) {
        guard process.isRunning else { return }
        var d = line
        d.append(0x0A)
        try? input.fileHandleForWriting.write(contentsOf: d)
    }

    public func close() {
        try? input.fileHandleForWriting.close()
        if process.isRunning { process.terminate() }
    }
}
