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

public enum MCPClientError: Error, Equatable, CustomStringConvertible {
    case closed
    case server(String)
    case timedOut
    public var description: String {
        switch self {
        case .closed: return "the Arclight tool server stopped"
        case .server(let m): return m
        case .timedOut: return "the Arclight tool server did not respond in time"
        }
    }
}

public final class MCPStdioClient: @unchecked Sendable {
    public private(set) var tools: [MCPToolInfo] = []
    public private(set) var instructions = ""

    private let rpc: JSONRPCClient
    private let lock = NSLock()
    private var started = false
    var handshakeTimeout: TimeInterval = 15

    public init(transport: MCPTransport) {
        rpc = JSONRPCClient(
            transport: transport,
            closedError: { [weak transport] in
                guard let p = transport as? ProcessTransport else { return MCPClientError.closed }
                if let e = p.lastTransportError {
                    return MCPClientError.server("the Arclight tool server stopped: \(e)")
                }
                let tail = p.stderrTail.trimmingCharacters(in: .whitespacesAndNewlines)
                if !tail.isEmpty {
                    return MCPClientError.server("the Arclight tool server stopped: \(tail.suffix(300))")
                }
                return MCPClientError.closed
            },
            serverError: { MCPClientError.server($0) })
        rpc.onCancelRequest = { id, client in
            client.notify(
                "notifications/cancelled",
                ["requestId": .number(Double(id)), "reason": "Stopped by the user"])
        }
    }

    deinit { rpc.close() }

    public var isClosed: Bool { rpc.isClosed }

    public func connect(clientName: String, version: String) async throws {
        if !lock.withLock({ started }) {
            try rpc.start()
            lock.withLock { started = true }
        }
        let r = try await rpc.request(
            "initialize",
            [
                "protocolVersion": "2025-06-18", "capabilities": [:],
                "clientInfo": ["name": .string(clientName), "version": .string(version)],
            ],
            timeout: handshakeTimeout)
        let notes = r["instructions"]?.string ?? ""
        rpc.notify("notifications/initialized")
        let list = try await rpc.request("tools/list", [:], timeout: handshakeTimeout)
        let listed = (list["tools"]?.array ?? []).compactMap { t -> MCPToolInfo? in
            guard let name = t["name"]?.string else { return nil }
            return MCPToolInfo(
                name: name, description: t["description"]?.string ?? "",
                inputSchema: t["inputSchema"] ?? ["type": "object", "properties": [:]])
        }
        lock.withLock {
            instructions = notes
            tools = listed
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

    /// Restarts the transport and handshake. In-flight requests fail with a closed
    /// error; earlier writes are never replayed against the fresh process.
    public func reconnect(clientName: String, version: String) async throws {
        rpc.close()
        lock.withLock {
            started = false
            tools = []
            instructions = ""
        }
        try await connect(clientName: clientName, version: version)
    }

    public func close() { rpc.close() }
}

public final class ProcessTransport: MCPTransport, @unchecked Sendable {
    private static let maxLineBytes = 16 * 1024 * 1024

    private let executable: URL
    private let arguments: [String]
    private let environment: [String: String]?
    private let lock = NSLock()
    private let writeLock = NSLock()
    private let stderr = BoundedText(cap: 8192)
    private var process: Process?
    private var input: Pipe?
    private var output: Pipe?
    private var errors: Pipe?
    private var buffer = Data()
    private var generation = 0
    private var finished = false
    private var closed = false
    private var transportError: String?
    private var onClose: (@Sendable () -> Void)?

    public init(executable: URL, arguments: [String], environment: [String: String]? = nil) {
        self.executable = executable
        self.arguments = arguments
        self.environment = environment
    }

    deinit { close() }

    public var stderrTail: String { stderr.text }
    public var lastTransportError: String? { lock.withLock { transportError } }

    public func start(onLine: @escaping @Sendable (Data) -> Void, onClose: @escaping @Sendable () -> Void) throws {
        lock.lock()
        if let old = process {
            old.terminationHandler = nil
            if old.isRunning { old.terminate() }
        }
        try? input?.fileHandleForWriting.close()
        output?.fileHandleForReading.readabilityHandler = nil
        errors?.fileHandleForReading.readabilityHandler = nil
        finished = true
        generation += 1
        let gen = generation
        finished = false
        closed = false
        buffer.removeAll()
        stderr.reset()
        transportError = nil
        self.onClose = onClose
        let p = Process()
        p.executableURL = executable
        p.arguments = arguments
        if let environment { p.environment = environment }
        let input = Pipe(), output = Pipe(), errors = Pipe()
        p.standardInput = input
        p.standardOutput = output
        p.standardError = errors
        process = p
        self.input = input
        self.output = output
        self.errors = errors
        lock.unlock()

        output.fileHandleForReading.readabilityHandler = { [weak self] h in
            let chunk = h.availableData
            guard let self else { return }
            if chunk.isEmpty {
                h.readabilityHandler = nil
                self.finish(gen)
                return
            }
            for line in self.lines(appending: chunk, generation: gen) { onLine(line) }
        }
        errors.fileHandleForReading.readabilityHandler = { [weak self] h in
            let d = h.availableData
            if d.isEmpty { h.readabilityHandler = nil } else { self?.appendStderr(d, generation: gen) }
        }
        p.terminationHandler = { [weak self] _ in self?.finish(gen) }
        signal(SIGPIPE, SIG_IGN)
        do {
            try p.run()
        } catch {
            lock.withLock { transportError = "could not start the tool server: \(error)" }
            finish(gen)
            throw error
        }
    }

    private func appendStderr(_ d: Data, generation gen: Int) {
        let current = lock.withLock { gen == generation }
        if current { stderr.append(d) }
    }

    private func finish(_ gen: Int) {
        let cb: (@Sendable () -> Void)? = lock.withLock {
            guard gen == generation, !finished else { return nil }
            finished = true
            return onClose
        }
        cb?()
    }

    private func lines(appending chunk: Data, generation gen: Int) -> [Data] {
        lock.lock()
        guard gen == generation, !closed else {
            lock.unlock()
            return []
        }
        buffer.append(chunk)
        var out: [Data] = []
        while let nl = buffer.firstIndex(of: 0x0A) {
            let line = buffer[buffer.startIndex..<nl]
            if !line.isEmpty { out.append(Data(line)) }
            buffer.removeSubrange(buffer.startIndex...nl)
        }
        var failure: (@Sendable () -> Void)?
        if buffer.count > Self.maxLineBytes {
            buffer.removeAll()
            transportError = "the tool server sent a line larger than \(Self.maxLineBytes / 1_048_576)MB"
            if !finished {
                finished = true
                failure = onClose
            }
        }
        lock.unlock()
        failure?()
        return out
    }

    public func send(_ line: Data) {
        lock.lock()
        guard let p = process, p.isRunning, let input, !closed else {
            lock.unlock()
            return
        }
        let handle = input.fileHandleForWriting
        let gen = generation
        lock.unlock()
        var d = line
        d.append(0x0A)
        writeLock.lock()
        do {
            try handle.write(contentsOf: d)
        } catch {
            lock.withLock {
                transportError = "writing to the tool server failed: \(error)"
                closed = true
            }
            finish(gen)
        }
        writeLock.unlock()
    }

    public func close() {
        lock.lock()
        closed = true
        let p = process
        let inputHandle = input?.fileHandleForWriting
        output?.fileHandleForReading.readabilityHandler = nil
        errors?.fileHandleForReading.readabilityHandler = nil
        lock.unlock()
        try? inputHandle?.close()
        if let p, p.isRunning { p.terminate() }
    }
}

private final class BoundedText: @unchecked Sendable {
    private let lock = NSLock()
    private var data = Data()
    private let cap: Int

    init(cap: Int) { self.cap = cap }

    func append(_ d: Data) {
        lock.lock()
        defer { lock.unlock() }
        if d.count >= cap {
            data = Data(d.suffix(cap))
        } else {
            data.append(d)
            if data.count > cap { data.removeSubrange(0..<(data.count - cap)) }
        }
    }

    var text: String { lock.withLock { String(decoding: data, as: UTF8.self) } }
    func reset() { lock.withLock { data.removeAll() } }
}
