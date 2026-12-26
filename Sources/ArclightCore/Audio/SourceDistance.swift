import Foundation

/// An ear-relative distance control. Leave the direct sound on the picture frame, darken
/// and narrow it with distance, and increase the ratio of reflected to direct sound. Process
/// continuously across offline render blocks, including the silence after the source ends.
struct SourceDistance {
    private struct Air {
        let presence: Float
        let air: Float
        let presenceGain: Float
        let airGain: Float
        var low: Float = 0
        var mid: Float = 0

        init(rate: Double, depth: Double) {
            presence = Float(1 - exp(-2 * .pi * 1700 / rate))
            air = Float(1 - exp(-2 * .pi * 5700 / rate))
            presenceGain = Float(pow(10, -5 * depth * depth / 20))
            airGain = Float(pow(10, -16 * depth / 20))
        }

        mutating func filter(_ sample: Float) -> Float {
            low += presence * (sample - low)
            mid += air * (sample - mid)
            return low + presenceGain * (mid - low) + airGain * (sample - mid)
        }
    }

    /// Feed-forward reflections. Spreading each arrival over a different path avoids
    /// the periodic ringing short feedback loops introduce on hard transients.
    private struct Reflection {
        let delay: Int
        let left: Float
        let right: Float
    }

    static let tail = 0.22
    private let direct: Float
    private let width: Float
    private let reflected: Float
    private let absorption: Float
    private let lowCut: Float
    private var left: Air
    private var right: Air
    private var wall: Float = 0
    private var bass: Float = 0
    private var history: [Float]
    private var cursor = 0
    private let reflections: [Reflection]

    init(rate: Double, amount: Double) {
        let depth = min(1, max(0, amount))
        // Relative perspective. The diffuse field varies much less than the direct path.
        direct = Float(1 / (1 + 4.8 * pow(depth, 1.45)))
        width = Float(1 - 0.76 * depth)
        reflected = Float(0.16 * (1 - exp(-3.1 * depth)))
        absorption = Float(1 - exp(-2 * .pi * (4400 - 2400 * depth) / rate))
        lowCut = Float(1 - exp(-2 * .pi * 118 / rate))
        left = Air(rate: rate, depth: depth)
        right = left
        history = [Float](repeating: 0, count: Int(ceil(rate * Self.tail)) + 1)

        // A distant source has a smaller delay between its direct path and its floor reflection.
        let first = 0.0064 / (1 + 5.2 * depth)
        var taps = [Reflection(delay: max(1, Int((first * rate).rounded())), left: 0.23, right: 0.23)]
        var random = SoundSynth.SplitMix(seed: 739)
        // A shared, stable acoustic space for different sources and all render block sizes.
        // The two ears hear different directions from the same succession of reflections.
        for i in 0..<64 {
            let time = 0.007 + (Double(i) + random.unit()) * 0.0029
            let scale = Float(0.344 * exp(-time * 24))
            let near: Float = (random.next() & 1 == 0 ? -1 : 1) * scale
            let far = Float(random.noise()) * 0.76 * scale
            let side = random.next() & 1 == 0
            taps.append(
                Reflection(
                    delay: max(1, Int((time * rate).rounded())),
                    left: side ? near : far, right: side ? far : near))
        }
        reflections = taps
    }

    mutating func process(_ l: Float, _ r: Float) -> (Float, Float) {
        guard reflected > 0 else { return (l, r) }
        let mid = 0.5 * (l + r)
        let side = 0.5 * (l - r) * width
        let dryL = left.filter(mid + side)
        let dryR = right.filter(mid - side)
        wall += absorption * (mid - wall)
        bass += lowCut * (wall - bass)
        history[cursor] = wall - bass
        var wetL: Float = 0, wetR: Float = 0
        for tap in reflections {
            let frame = cursor - tap.delay
            let sample = history[frame < 0 ? frame + history.count : frame]
            wetL += tap.left * sample
            wetR += tap.right * sample
        }
        cursor += 1
        if cursor == history.count { cursor = 0 }
        return (direct * dryL + reflected * wetL, direct * dryR + reflected * wetR)
    }
}
