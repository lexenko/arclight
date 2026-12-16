import SwiftUI

class FrameQueue: ObservableObject {
    @Published private(set) var images: [String: CGImage] = [:]
    @Published private(set) var failed: Set<String> = []

    private var queue: [String] = []
    private var jobs: [String: () -> CGImage?] = [:]
    private var running = false
    private var currentKey: String?
    private var generation = 0
    private let delay: Double
    private let cap: Int
    private let offMain: Bool

    // One serial queue for every off-main queue, so Metal renders never overlap.
    static let renderQueue = DispatchQueue(label: "arclight.framequeue.render", qos: .userInitiated)

    init(delay: Double, cap: Int, offMain: Bool = false) {
        self.delay = delay
        self.cap = cap
        self.offMain = offMain
    }

    deinit { generation += 1 }

    func enqueue(_ key: String, _ job: @escaping () -> CGImage?) {
        guard images[key] == nil, jobs[key] == nil else { return }
        failed.remove(key)
        jobs[key] = job
        queue.append(key)
        pump()
    }

    func cancel(_ key: String) {
        queue.removeAll { $0 == key }
        jobs.removeValue(forKey: key)
        failed.remove(key)
        if currentKey == key { currentKey = nil }
    }

    func cancelAll() {
        queue.removeAll()
        jobs.removeAll()
        failed.removeAll()
        currentKey = nil
        generation += 1
    }

    func retry(_ key: String) {
        guard failed.contains(key), jobs[key] != nil else { return }
        failed.remove(key)
        queue.append(key)
        pump()
    }

    func retryAll() {
        for key in Array(failed) { retry(key) }
    }

    private func pump() {
        guard !running, !queue.isEmpty else { return }
        running = true
        let gen = generation
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
            guard let self else { return }
            self.running = false
            guard gen == self.generation, !self.queue.isEmpty else { return }
            let key = self.queue.removeFirst()
            guard let job = self.jobs[key] else { self.pump(); return }
            self.running = true
            self.currentKey = key
            let work = { [weak self] in
                let img = job()
                DispatchQueue.main.async {
                    guard let self else { return }
                    self.running = false
                    guard gen == self.generation, self.currentKey == key else { self.pump(); return }
                    self.currentKey = nil
                    if let img {
                        if self.images.count > self.cap { self.images.removeAll() }
                        self.images[key] = img
                        self.jobs.removeValue(forKey: key)
                        self.failed.remove(key)
                    } else if self.offMain {
                        // Keep the job so the caller can offer a retry instead of spinning.
                        self.failed.insert(key)
                    } else {
                        // Legacy main-queue callers re-enqueue on their next request.
                        self.jobs.removeValue(forKey: key)
                    }
                    self.pump()
                }
            }
            if self.offMain { Self.renderQueue.async(execute: work) } else { work() }
        }
    }
}
