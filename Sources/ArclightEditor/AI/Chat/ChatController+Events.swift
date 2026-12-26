import ArclightCore
import Foundation

extension ChatController {
    func eventSink() -> @Sendable (ChatEvent) -> Void {
        let inbox = self.inbox
        return { [weak self] event in
            if inbox.post(event) {
                DispatchQueue.main.asyncAfter(deadline: .now() + 1 / 30) { self?.drain() }
            }
        }
    }

    func drain() {
        let events = inbox.take()
        guard !events.isEmpty else { return }
        let now = Date()
        var t = transcript
        var l = limits
        for (event, timestamp) in events {
            streamRate.record(event, at: timestamp)
            if case .limits(let report) = event {
                l = report.merged(onto: l)
            } else {
                t.apply(event, now: now)
            }
        }
        transcript = t
        refreshStreamRate()
        if l != limits { limits = l }
        revision += 1
        if Date().timeIntervalSince(lastSave) > 4 {
            lastSave = Date()
            persist()
        }
    }

    private func refreshStreamRate() {
        let now = ProcessInfo.processInfo.systemUptime
        let waiting = waitingForChoice || transcript.pendingApproval != nil
        liveTokensPerSecond = waiting || stopping ? nil : streamRate.live(at: now)
        guard liveTokensPerSecond != nil, let expires = streamRate.expires, rateExpiry == nil else { return }
        // Recheck at expiry even if the provider never sends another event.
        let task = DispatchWorkItem { [weak self] in
            self?.rateExpiry = nil
            self?.refreshStreamRate()
        }
        rateExpiry = task
        DispatchQueue.main.asyncAfter(deadline: .now() + max(0, expires - now), execute: task)
    }

    func replay(_ events: [ChatEvent]) {
        if !running { running = true }
        for e in events { _ = inbox.post(e) }
        drain()
    }

}

final class EventInbox: @unchecked Sendable {
    private var events: [(ChatEvent, TimeInterval)] = []
    private let lock = NSLock()

    func post(_ e: ChatEvent) -> Bool {
        lock.withLock {
            events.append((e, ProcessInfo.processInfo.systemUptime))
            return events.count == 1
        }
    }

    func take() -> [(ChatEvent, TimeInterval)] {
        lock.withLock {
            defer { events = [] }
            return events
        }
    }
}
