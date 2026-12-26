import Foundation
import Testing

@testable import ArclightCore

private final class RestartableTransport: MCPTransport, @unchecked Sendable {
    private let lock = NSLock()
    private var onLine: (@Sendable (Data) -> Void)?
    private var onClose: (@Sendable () -> Void)?
    private var sent: [JSONValue] = []
    private(set) var starts = 0
    var respond: ((JSONValue, RestartableTransport) -> Void)?

    func start(onLine: @escaping @Sendable (Data) -> Void, onClose: @escaping @Sendable () -> Void) throws {
        lock.withLock {
            self.onLine = onLine
            self.onClose = onClose
            starts += 1
        }
    }

    func send(_ line: Data) {
        guard let msg = try? JSONDecoder().decode(JSONValue.self, from: line) else { return }
        lock.withLock { sent.append(msg) }
        respond?(msg, self)
    }

    func push(_ v: JSONValue) {
        guard let d = try? JSONEncoder().encode(v) else { return }
        let cb = lock.withLock { onLine }
        cb?(d)
    }

    func close() {
        let cb = lock.withLock { onClose }
        cb?()
    }

    var sentMessages: [JSONValue] { lock.withLock { sent } }
}

private func serve(_ t: RestartableTransport, callReply: ((JSONValue) -> JSONValue?)? = nil) {
    t.respond = { msg, t in
        guard let method = msg["method"]?.string, let id = msg["id"] else { return }
        switch method {
        case "initialize":
            t.push(["jsonrpc": "2.0", "id": id, "result": ["instructions": "notes"]])
        case "tools/list":
            t.push([
                "jsonrpc": "2.0", "id": id,
                "result": ["tools": [["name": "echo", "inputSchema": ["type": "object"]]]],
            ])
        case "tools/call":
            if let reply = callReply?(msg) { t.push(["jsonrpc": "2.0", "id": id, "result": reply]) }
        default: break
        }
    }
}

private func waitUntil(_ label: String, timeout: TimeInterval = 5, _ cond: @escaping () -> Bool) async {
    let deadline = Date().addingTimeInterval(timeout)
    while !cond() {
        if Date() >= deadline {
            Issue.record("timed out waiting for \(label)")
            return
        }
        try? await Task.sleep(nanoseconds: 10_000_000)
    }
}

@Suite(.serialized) struct MCPStdioReconnectTests {
    @Test func reconnectFailsInFlightCallsWithoutReplayingWrites() async throws {
        let t = RestartableTransport()
        serve(t) { msg in
            if msg["params"]?["arguments"]?["hang"]?.bool == true { return nil }
            return ["content": [["type": "text", "text": "hi"]], "isError": false]
        }
        let client = MCPStdioClient(transport: t)
        defer { client.close() }
        try await client.connect(clientName: "c", version: "1")
        #expect(client.tools.map(\.name) == ["echo"])

        let callTask = Task { try await client.call("echo", ["hang": true]) }
        await waitUntil("the hanging tools/call to be sent") {
            t.sentMessages.contains { $0["method"]?.string == "tools/call" }
        }
        try await client.reconnect(clientName: "c", version: "1")
        await #expect(throws: MCPClientError.closed) { try await callTask.value }

        let methods = t.sentMessages.compactMap { $0["method"]?.string }
        #expect(methods.filter { $0 == "tools/call" }.count == 1)
        #expect(methods.filter { $0 == "initialize" }.count == 2)
        #expect(methods.filter { $0 == "tools/list" }.count == 2)
        #expect(t.starts == 2)

        let (content, isError) = try await client.call("echo", ["hang": false])
        #expect(!isError)
        #expect(content.first?["text"]?.string == "hi")
    }

    @Test func requestTimeoutFailsPendingButKeepsTheConnection() async throws {
        let t = RestartableTransport()
        let rpc = JSONRPCClient(
            transport: t, closedError: { MCPClientError.closed }, serverError: { MCPClientError.server($0) })
        defer { rpc.close() }
        try rpc.start()
        await #expect(throws: MCPClientError.timedOut) { try await rpc.request("slow", [:], timeout: 0.05) }
        #expect(!rpc.isClosed)

        t.push(["jsonrpc": "2.0", "id": 1, "result": [:]])
        t.respond = { msg, t in
            guard let id = msg["id"] else { return }
            t.push(["jsonrpc": "2.0", "id": id, "result": ["ok": true]])
        }
        let r = try await rpc.request("fast", [:])
        #expect(r["ok"]?.bool == true)
    }

    @Test func connectTimesOutOnASilentServer() async throws {
        let client = MCPStdioClient(transport: RestartableTransport())
        defer { client.close() }
        client.handshakeTimeout = 0.05
        await #expect(throws: MCPClientError.timedOut) { try await client.connect(clientName: "c", version: "1") }
        #expect(!client.isClosed)
    }

    @Test func processTransportBoundsStderrAndRestarts() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("mcp-stdio-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let script = dir.appendingPathComponent("srv.sh")
        try Data(
            """
            #!/bin/sh
            head -c 10000 /dev/zero | tr '\\0' 'x' >&2
            echo '{"jsonrpc":"2.0","id":1,"result":{"ok":true}}'
            read line
            echo '{"jsonrpc":"2.0","id":2,"result":{"echo":true}}'
            """.utf8
        ).write(to: script)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: script.path)

        let tp = ProcessTransport(executable: URL(fileURLWithPath: "/bin/sh"), arguments: [script.path])
        let lock = NSLock()
        final class Events: @unchecked Sendable {
            var lines: [Data] = []
            var closes = 0
        }
        let events = Events()
        try tp.start(
            onLine: { d in lock.withLock { events.lines.append(d) } },
            onClose: { lock.withLock { events.closes += 1 } })
        await waitUntil("the first stdout line") { lock.withLock { events.lines.count } >= 1 }
        tp.send(Data("{\"jsonrpc\":\"2.0\",\"id\":2,\"method\":\"ping\"}".utf8))
        await waitUntil("the echoed stdout line") { lock.withLock { events.lines.count } >= 2 }

        let tail = tp.stderrTail
        #expect(tail.utf8.count <= 8192)
        #expect(tail.utf8.count > 0)
        #expect(tail.allSatisfy { $0 == "x" })
        #expect(lock.withLock { events.closes } <= 1)

        tp.close()
        await waitUntil("the close callback") { lock.withLock { events.closes } >= 1 }

        lock.withLock { events.lines.removeAll() }
        try tp.start(
            onLine: { d in lock.withLock { events.lines.append(d) } },
            onClose: { lock.withLock { events.closes += 1 } })
        await waitUntil("stdout after restart") { lock.withLock { events.lines.count } >= 1 }
        #expect(tp.stderrTail.utf8.count > 0)
        tp.close()
    }

    @Test func malformedIDsCannotConsumeTheNextPendingRequest() async throws {
        let transport = RestartableTransport()
        let rpc = JSONRPCClient(
            transport: transport, closedError: { MCPClientError.closed }, serverError: { MCPClientError.server($0) })
        defer { rpc.close() }
        transport.respond = { message, transport in
            guard let id = message["id"] else { return }
            for invalid: JSONValue in [1.5, true, 1e100, "1.7", "NaN"] {
                transport.push(["jsonrpc": "2.0", "id": invalid, "result": "wrong"])
            }
            transport.push(["jsonrpc": "2.0", "id": id, "result": "correct"])
        }
        try rpc.start()
        let result = try await rpc.request("ping", [:], timeout: 2)
        #expect(result == "correct")
    }
}
