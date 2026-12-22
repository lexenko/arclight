import ArclightCore
import Foundation

/// The provider may send a complete message in one event. Only consecutive deltas
/// give us an interval over which we can estimate the rate of streamed text.
struct ChatStreamRate {
    static let idleInterval: TimeInterval = 1.5
    private static let window: TimeInterval = 4
    private struct Sample {
        let time: TimeInterval
        let characters: Int
    }

    private var samples: [Sample] = []
    private var thinking = false
    private var tools = Set<String>()
    private var totalCharacters = 0
    private var totalSeconds: TimeInterval = 0
    private var counted = false

    mutating func record(_ event: ChatEvent, at time: TimeInterval) {
        switch event {
        case .text(let text): append(text, thinking: false, at: time)
        case .thinking(let text): append(text, thinking: true, at: time)
        case .limits: break
        case .usage(let usage) where usage.scope == .occupancy: break
        case .toolStart(let id, _, _):
            tools.insert(id)
            resetWindow()
        case .toolEnd(let id, _, _, _):
            tools.remove(id)
            resetWindow()
        case .approval, .choice, .notice, .reviewHeld, .plan, .usage:
            resetWindow()
        }
    }

    private mutating func resetWindow() {
        samples.removeAll(keepingCapacity: true)
        counted = false
    }

    private mutating func append(_ text: String, thinking: Bool, at time: TimeInterval) {
        guard tools.isEmpty, !text.isEmpty else { return }
        if let previous = samples.last,
            thinking != self.thinking || time - previous.time >= Self.idleInterval || time < previous.time
        {
            resetWindow()
        }
        self.thinking = thinking
        let previous = samples.last
        let sample = Sample(time: time, characters: (previous?.characters ?? 0) + text.count)
        samples.append(sample)
        while let first = samples.first, time - first.time > Self.window { samples.removeFirst() }
        // Exclude the first chunk, whose generation time is unknown. Count only
        // intervals from sustained streams in the saved turn estimate.
        if let start = counted ? previous : baseline {
            totalCharacters += sample.characters - start.characters
            totalSeconds += time - start.time
            counted = true
        }
    }

    private var baseline: Sample? {
        guard samples.count >= 4, let first = samples.first, let last = samples.last,
            last.time - first.time >= 0.6
        else { return nil }
        return first
    }

    var expires: TimeInterval? { samples.last.map { $0.time + Self.idleInterval } }

    func live(at now: TimeInterval) -> Double? {
        guard let first = baseline, let last = samples.last, now - last.time < Self.idleInterval else { return nil }
        return Double(last.characters - first.characters) / 4 / (last.time - first.time)
    }

    var average: Double? { totalSeconds > 0 ? Double(totalCharacters) / 4 / totalSeconds : nil }
}
