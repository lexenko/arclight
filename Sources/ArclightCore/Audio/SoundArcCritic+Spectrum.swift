import Foundation

extension SoundArcCritic {
    /// One power value per band, per frame. Bin membership and the window
    /// are independent of the input. Scratch buffers stay local to each analysis.
    struct Spectrum {
        static let frame = 2048
        static let hop = 480
        static let frameSeconds = Double(frame) / Stereo.rate
        static let hopSeconds = Double(hop) / Stereo.rate
        static let bandNames = AudioDescriptors.bandNames
        private static let bandByBin: [Int] = {
            let edges = AudioDescriptors.bandEdges
            let hz = Stereo.rate / Double(frame)
            return (0..<(frame / 2)).map { bin in
                edges.firstIndex { Double(bin) * hz < $0 } ?? edges.count
            }
        }()

        let powers: [[Double]]

        init?(_ audio: Stereo) {
            let frame = Self.frame
            let count = audio.count <= frame ? 1 : (audio.count - frame) / Self.hop + 1
            guard var spectrum = HannSpectrum(frame: frame) else { return nil }
            let binBands = Self.bandByBin
            var result: [[Double]] = []
            result.reserveCapacity(count)
            for f in 0..<count {
                let start = f * Self.hop
                var bands = [Double](repeating: 0, count: Self.bandNames.count)
                for channel in [audio.l, audio.r] {
                    spectrum.analyze(channel, start: start)
                    for bin in 1..<(frame / 2) {
                        bands[binBands[bin]] += Double(spectrum.power(at: bin))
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
