import Foundation

@testable import ArclightCore

/// Collect callbacks from a backend while allowing tests to inspect a consistent snapshot.
final class ChatEventRecorder: @unchecked Sendable {
    private let lock = NSLock()
    private var stored: [ChatEvent] = []

    func add(_ event: ChatEvent) { lock.withLock { stored.append(event) } }
    func clear() { lock.withLock { stored.removeAll() } }

    var events: [ChatEvent] { lock.withLock { stored } }

    var usage: [ChatUsage] {
        events.compactMap { event in
            if case .usage(let usage) = event { return usage }
            return nil
        }
    }
}
