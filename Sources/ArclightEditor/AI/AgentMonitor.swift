import ArclightCore
import Foundation

final class AgentMonitor: ObservableObject {
    static let shared = AgentMonitor()

    @Published private(set) var agents: [AgentPresence] = []
    private let queue = DispatchQueue(label: "arclight.agents", qos: .utility)
    private var timer: DispatchSourceTimer?
    private var faked = false

    private init() { start() }

    private func start() {
        let t = DispatchSource.makeTimerSource(queue: queue)
        t.schedule(deadline: .now(), repeating: 1, leeway: .milliseconds(200))
        t.setEventHandler { [weak self] in
            let a = Presence.agents()
            DispatchQueue.main.async {
                guard let self, !self.faked, a != self.agents else { return }
                self.agents = a
            }
        }
        t.resume()
        timer = t
    }

    func fake(_ a: [AgentPresence]) {
        faked = true
        timer?.cancel(); timer = nil
        agents = a
    }

    func disconnect(_ a: AgentPresence) {
        agents.removeAll { $0.pid == a.pid }
        guard !faked else { return }
        queue.async {
            if Presence.isArclightProcess(a.pid) { kill(a.pid, SIGTERM) }
            Presence.remove(pid: a.pid)
        }
    }
}
