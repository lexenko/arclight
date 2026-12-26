import Foundation

@testable import ArclightCore

/// Script a server response inline, after recording the outbound message.
/// Invoke callbacks outside the lock so that a response can trigger another request.
final class TestRPCTransport: MCPTransport, @unchecked Sendable {
    private let lock = NSLock()
    private var onLine: (@Sendable (Data) -> Void)?
    private var onClose: (@Sendable () -> Void)?
    private var sent: [JSONValue] = []
    private var started = 0
    private var responder: ((JSONValue, TestRPCTransport) -> Void)?

    var starts: Int { lock.withLock { started } }
    var sentMessages: [JSONValue] { lock.withLock { sent } }
    var onSend: ((JSONValue, TestRPCTransport) -> Void)? {
        get { lock.withLock { responder } }
        set { lock.withLock { responder = newValue } }
    }

    func start(onLine: @escaping @Sendable (Data) -> Void, onClose: @escaping @Sendable () -> Void) throws {
        lock.withLock {
            self.onLine = onLine
            self.onClose = onClose
            started += 1
        }
    }

    func send(_ line: Data) {
        guard let message = try? JSONDecoder().decode(JSONValue.self, from: line) else { return }
        lock.withLock { sent.append(message) }
        onSend?(message, self)
    }

    func push(_ value: JSONValue) {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.withoutEscapingSlashes]
        guard let data = try? encoder.encode(value) else { return }
        let callback = lock.withLock { onLine }
        callback?(data)
    }

    func close() {
        let callback = lock.withLock { onClose }
        callback?()
    }
}
