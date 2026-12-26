import Foundation

final class JSONRPCClient: @unchecked Sendable {
    private let transport: MCPTransport
    private let lock = NSLock()
    private var nextId = 1
    private var pending: [Int: CheckedContinuation<JSONValue, Error>] = [:]
    private var closed = false
    var isClosed: Bool { lock.withLock { closed } }
    private let makeClosedError: @Sendable () -> Error
    private let makeServerError: @Sendable (String) -> Error
    private let makeTimeoutError: @Sendable () -> Error

    var onNotification: (@Sendable (String, JSONValue?) -> Void)?
    var onServerRequest: (@Sendable (JSONValue, String, JSONValue?) -> Void)?
    var onCancelRequest: (@Sendable (Int, JSONRPCClient) -> Void)?
    var onClose: (@Sendable () -> Void)?

    init(
        transport: MCPTransport,
        closedError: @escaping @Sendable () -> Error,
        serverError: @escaping @Sendable (String) -> Error,
        timeoutError: @escaping @Sendable () -> Error = { MCPClientError.timedOut }
    ) {
        self.transport = transport
        self.makeClosedError = closedError
        self.makeServerError = serverError
        self.makeTimeoutError = timeoutError
    }

    deinit { transport.close() }

    func start() throws {
        lock.withLock { closed = false }
        try transport.start(
            onLine: { [weak self] in self?.received($0) },
            onClose: { [weak self] in self?.failAll() })
    }

    func close() {
        transport.close()
        failAll()
    }

    func request(
        _ method: String, _ params: [String: JSONValue], cancelSession: String? = nil, timeout: TimeInterval? = nil
    ) async throws -> JSONValue {
        let id = lock.withLock { () -> Int in
            nextId += 1
            return nextId - 1
        }
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (c: CheckedContinuation<JSONValue, Error>) in
                lock.lock()
                if closed {
                    lock.unlock()
                    c.resume(throwing: makeClosedError())
                    return
                }
                if Task.isCancelled {
                    lock.unlock()
                    c.resume(throwing: CancellationError())
                    return
                }
                pending[id] = c
                lock.unlock()
                write([
                    "jsonrpc": "2.0", "id": .number(Double(id)), "method": .string(method), "params": .object(params),
                ])
                if let timeout {
                    DispatchQueue.global().asyncAfter(deadline: .now() + timeout) { [weak self] in
                        guard let self, let c = self.lock.withLock({ self.pending.removeValue(forKey: id) })
                        else { return }
                        c.resume(throwing: self.makeTimeoutError())
                    }
                }
            }
        } onCancel: {
            if let cancelSession {
                notify("session/cancel", ["sessionId": .string(cancelSession)])
                DispatchQueue.global().asyncAfter(deadline: .now() + 1.8) { [weak self] in
                    guard let self, let c = self.lock.withLock({ self.pending.removeValue(forKey: id) }) else { return }
                    c.resume(throwing: CancellationError())
                    self.close()
                }
                return
            }
            lock.lock()
            let c = pending.removeValue(forKey: id)
            lock.unlock()
            guard let c else { return }
            onCancelRequest?(id, self)
            c.resume(throwing: CancellationError())
        }
    }

    func notify(_ method: String, _ params: [String: JSONValue]? = nil) {
        var msg: [String: JSONValue] = ["jsonrpc": "2.0", "method": .string(method)]
        if let params { msg["params"] = .object(params) }
        write(.object(msg))
    }

    func respond(id: JSONValue, result: JSONValue) {
        write(["jsonrpc": "2.0", "id": id, "result": result])
    }

    func respondError(id: JSONValue, code: Int, message: String) {
        write(["jsonrpc": "2.0", "id": id, "error": ["code": .number(Double(code)), "message": .string(message)]])
    }

    func write(_ v: JSONValue) {
        guard let d = try? JSONFormat.wire().encode(v) else { return }
        transport.send(d)
    }

    private func received(_ line: Data) {
        guard let msg = try? JSONDecoder().decode(JSONValue.self, from: line) else { return }
        let method = msg["method"]?.string
        let id = msg["id"]
        if let method, let id, id != .null {
            onServerRequest?(id, method, msg["params"])
            return
        }
        if let method {
            onNotification?(method, msg["params"])
            return
        }
        // Match only our integer request IDs. Coercing booleans or truncating
        // fractions can deliver a response to a different pending request.
        let responseID: Int?
        switch id {
        case .number(let number): responseID = Int(exactly: number)
        case .string(let text): responseID = Int(text)
        default: return
        }
        guard let numId = responseID else { return }
        let c = lock.withLock { pending.removeValue(forKey: numId) }
        guard let c else { return }
        if let err = msg["error"] {
            c.resume(throwing: makeServerError(err["message"]?.string ?? "server error"))
        } else {
            c.resume(returning: msg["result"] ?? .null)
        }
    }

    private func failAll() {
        let all: [CheckedContinuation<JSONValue, Error>] = lock.withLock {
            closed = true
            let values = Array(pending.values)
            pending.removeAll()
            return values
        }
        onClose?()
        let err = makeClosedError()
        for c in all { c.resume(throwing: err) }
    }
}
