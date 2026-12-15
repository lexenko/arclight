import Foundation
import Observation
import os

/// One serial writer per project. Retain only the newest failed operation for each file.
final class ChatPersistence: Sendable {
    typealias Write = @Sendable () throws -> Void
    private struct Failure: Sendable {
        let write: Write
        let message: String
    }
    @MainActor @Observable fileprivate final class Status {
        var failure: String?
        nonisolated init() {}
    }
    private let status = Status()
    @MainActor var failure: String? { status.failure }
    private let queue = DispatchQueue(label: "arclight.chat.save", qos: .utility)
    private let pending = OSAllocatedUnfairLock(initialState: [String: Failure]())

    func submit(_ key: String, _ write: @escaping Write) {
        queue.async { [self] in
            attempt(key, write)
            publish()
        }
    }

    private func attempt(_ key: String, _ write: @escaping Write) {
        let failure: Failure?
        do { try write(); failure = nil } catch { failure = Failure(write: write, message: error.localizedDescription) }
        pending.withLock { $0[key] = failure }
    }

    private func publish() {
        let error = pending.withLock { $0.values.first?.message }
        DispatchQueue.main.async { [status] in status.failure = error }
    }

    @discardableResult func retryAndFlush() -> Bool {
        queue.sync {
            let failed = pending.withLock { $0 }
            for (key, entry) in failed { attempt(key, entry.write) }
            publish()
            return pending.withLock { $0.isEmpty }
        }
    }
}
