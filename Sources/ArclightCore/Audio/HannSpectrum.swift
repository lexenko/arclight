import Accelerate

/// Forward transform of one Hann-windowed frame. Callers choose the frame,
/// hop and band aggregation. Scratch space belongs to a single analysis.
struct HannSpectrum {
    private let transform: vDSP.DiscreteFourierTransform<Float>
    private let window: [Float]
    private let zeros: [Float]
    private var input: [Float]
    private var real: [Float]
    private var imaginary: [Float]

    init?(frame: Int) {
        guard frame > 0,
            let transform = try? vDSP.DiscreteFourierTransform(
                previous: nil, count: frame, direction: .forward, transformType: .complexComplex, ofType: Float.self)
        else { return nil }
        self.transform = transform
        window = vDSP.window(ofType: Float.self, usingSequence: .hanningDenormalized, count: frame, isHalfWindow: false)
        zeros = [Float](repeating: 0, count: frame)
        input = zeros
        real = zeros
        imaginary = zeros
    }

    /// A centred frame can overhang either end. Clear both sides on every
    /// partial read so no signal leaks in from the last column or channel.
    mutating func analyze(_ samples: [Float], start: Int) {
        let frame = window.count
        if start >= 0, start <= samples.count - frame {
            vDSP.multiply(samples[start..<(start + frame)], window, result: &input)
        } else {
            vDSP.clear(&input)
            if start > -frame && start < samples.count {
                let lower = max(0, -start), upper = min(frame, samples.count - start)
                for i in lower..<upper { input[i] = samples[start + i] * window[i] }
            }
        }
        transform.transform(
            inputReal: input, inputImaginary: zeros, outputReal: &real, outputImaginary: &imaginary)
    }

    func power(at bin: Int) -> Float {
        real[bin] * real[bin] + imaginary[bin] * imaginary[bin]
    }
}
