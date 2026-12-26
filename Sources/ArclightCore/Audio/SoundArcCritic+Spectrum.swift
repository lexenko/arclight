import Accelerate
import Foundation

extension SoundArcCritic {
    /// One power value per band, per frame. Bin membership and the window
    /// are independent of the input. Scratch buffers stay local to each analysis.
    struct Spectrum {
        static let frame = 2048
        static let hop = 480
        static let frameSeconds = Double(frame) / Stereo.rate
        static let hopSeconds = Double(hop) / Stereo.rate
        static let bandNames = ["sub <80", "bass 80–250", "mid 250–2k", "presence 2–5k", "high 5–10k", "air >10k"]
        private static let bandByBin: [Int] = {
            let edges: [Double] = [80, 250, 2000, 5000, 10000]
            let hz = Stereo.rate / Double(frame)
            return (0..<(frame / 2)).map { bin in
                edges.firstIndex { Double(bin) * hz < $0 } ?? edges.count
            }
        }()
        private static let window = vDSP.window(
            ofType: Float.self, usingSequence: .hanningDenormalized, count: frame, isHalfWindow: false)

        let powers: [[Double]]

        init?(_ audio: Stereo) {
            let frame = Self.frame
            let count = audio.count <= frame ? 1 : (audio.count - frame) / Self.hop + 1
            guard
                let dft = try? vDSP.DiscreteFourierTransform(
                    previous: nil, count: frame, direction: .forward, transformType: .complexComplex, ofType: Float.self
                )
            else { return nil }
            let zeros = [Float](repeating: 0, count: frame)
            let binBands = Self.bandByBin
            var samples = zeros, re = zeros, im = zeros
            var result: [[Double]] = []
            result.reserveCapacity(count)
            for f in 0..<count {
                let start = f * Self.hop
                let n = min(frame, audio.count - start)
                var bands = [Double](repeating: 0, count: Self.bandNames.count)
                for channel in [audio.l, audio.r] {
                    // Only an input shorter than one frame needs zero padding.
                    if n == frame {
                        vDSP.multiply(channel[start..<(start + frame)], Self.window, result: &samples)
                    } else {
                        for i in 0..<n { samples[i] = channel[i] * Self.window[i] }
                    }
                    dft.transform(inputReal: samples, inputImaginary: zeros, outputReal: &re, outputImaginary: &im)
                    for bin in 1..<(frame / 2) {
                        bands[binBands[bin]] += Double(re[bin] * re[bin] + im[bin] * im[bin])
                    }
                }
                result.append(bands)
            }
            powers = result
        }

        static func duration(of run: ClosedRange<Int>) -> Double {
            Double(run.upperBound - run.lowerBound) * hopSeconds + frameSeconds
        }

        /// Compare the estimated mix with and without one competitor. Preserve
        /// the target power as the weight when combining the dominant bands.
        func improvement(
            omitting competitor: Spectrum, from rest: Spectrum, run: ClosedRange<Int>, bands: [Int]
        ) -> Double {
            let frames = min(competitor.powers.count, run.count)
            let epsilon = 1e-12
            var improvement = 0.0
            var weight = 0.0
            for b in bands {
                var targetSum = 0.0, restSum = 0.0, competitorSum = 0.0
                for f in 0..<frames {
                    let index = run.lowerBound + f
                    targetSum += powers[index][b]
                    restSum += rest.powers[index][b]
                    competitorSum += competitor.powers[f][b]
                }
                let current = 10 * log10((targetSum + epsilon) / (restSum + epsilon))
                let remaining = max(restSum - competitorSum, 0) + epsilon
                let omitted = 10 * log10((targetSum + epsilon) / remaining)
                improvement += (omitted - current) * targetSum
                weight += targetSum
            }
            return weight > 0 ? improvement / weight : 0
        }
    }
}
