import SwiftUI

class FrameQueue: ObservableObject {
    @Published private(set) var images: [String: CGImage] = [:]
    private var queue: [(key: String, job: () -> CGImage?)] = []
    private var running = false
    private let delay: Double
    private let cap: Int

    init(delay: Double, cap: Int) { self.delay = delay; self.cap = cap }

    func enqueue(_ key: String, _ job: @escaping () -> CGImage?) {
        guard images[key] == nil, !queue.contains(where: { $0.key == key }) else { return }
        queue.append((key, job))
        pump()
    }

    func cancel(_ key: String) { queue.removeAll { $0.key == key } }

    private func pump() {
        guard !running, !queue.isEmpty else { return }
        running = true
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
            guard let self else { return }
            self.running = false
            guard !self.queue.isEmpty else { return }
            let next = self.queue.removeFirst()
            if let img = next.job() {
                if self.images.count > self.cap { self.images.removeAll() }
                self.images[next.key] = img
            }
            self.pump()
        }
    }
}
