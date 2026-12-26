import Foundation

extension SoundArcCritic {
    /// Interpret every obligation on the same timeline. Clamp before converting
    /// to samples so even a far-out request can be reported without overflowing.
    struct Window {
        let seconds: ClosedRange<Double>
        let samples: Range<Int>
        var span: Double { seconds.upperBound - seconds.lowerBound }
        var label: String { SoundArcCritic.label(seconds.lowerBound, seconds.upperBound) }

        init?(from: Double, to: Double, duration: Double, minimum: Double) {
            let lo = max(0, from), hi = min(duration, to)
            guard hi - lo > minimum,
                let start = Int(exactly: (lo * Stereo.rate).rounded()),
                let end = Int(exactly: (hi * Stereo.rate).rounded()), end > start
            else { return nil }
            seconds = lo...hi
            samples = start..<end
        }
    }

    static func label(_ lo: Double, _ hi: Double) -> String {
        "\(Format.number(lo.rounded(places: 2)))–\(Format.number(hi.rounded(places: 2)))s"
    }

    /// A single short dropout is allowed for music activity. Masking requires
    /// strictly consecutive frames. Both spans include the final analysis window.
    static func runs(count: Int, allowingGap gap: Int = 0, includes: (Int) -> Bool) -> [ClosedRange<Int>] {
        var runs: [ClosedRange<Int>] = []
        for index in 0..<count where includes(index) {
            if let last = runs.last, index <= last.upperBound + gap + 1 {
                runs[runs.count - 1] = last.lowerBound...index
            } else {
                runs.append(index...index)
            }
        }
        return runs
    }

    static func rmsDB(_ s: Stereo, range: Range<Int>? = nil) -> Double {
        let r = (range ?? 0..<s.count).clamped(to: 0..<s.count)
        guard !r.isEmpty else { return -120 }
        var sum = 0.0
        for i in r {
            let l = Double(s.l[i]), rr = Double(s.r[i])
            sum += l * l + rr * rr
        }
        let mean = sum / Double(r.count * 2)
        return mean > 1e-12 ? 10 * log10(mean) : -120
    }

    static func percentile(_ values: [Double], _ p: Double) -> Double {
        guard !values.isEmpty else { return -120 }
        let sorted = values.sorted()
        let idx = min(max(0, p), 1) * Double(sorted.count - 1)
        let low = Int(floor(idx)), high = Int(ceil(idx))
        let fraction = idx - Double(low)
        return sorted[low] + (sorted[high] - sorted[low]) * fraction
    }
}

extension SoundArcCritic.Context {
    func comparison(_ seconds: ClosedRange<Double>, margin: Double = 0.5) -> String {
        SoundArcCritic.label(max(0, seconds.lowerBound - margin), min(duration, seconds.upperBound + margin))
    }

    func sum(in range: Range<Int>, where include: (SoundArcCritic.Track) -> Bool) -> Stereo {
        var result = Stereo(count: range.count)
        for track in tracks where include(track) && track.range.overlaps(range) {
            result.add(track.audio, at: track.start - range.lowerBound)
        }
        return result
    }

    func contributors(
        in range: Range<Int>, above floor: Double, where include: (SoundArcCritic.Track) -> Bool
    ) -> [(id: String, rms: Double)] {
        var scored: [(id: String, rms: Double)] = []
        for track in tracks where include(track) && track.range.overlaps(range) {
            let overlap = track.range.clamped(to: range)
            let local = (overlap.lowerBound - track.start)..<(overlap.upperBound - track.start)
            let level = SoundArcCritic.rmsDB(track.audio, range: local)
            if level > floor { scored.append((track.id, level)) }
        }
        scored.sort {
            if abs($0.rms - $1.rms) > 1e-9 { return $0.rms > $1.rms }
            return $0.id < $1.id
        }
        return Array(scored.prefix(4))
    }
}

extension SoundArcCritic.CheckResult {
    mutating func window(
        from: Double, to: Double, duration: Double, minimum: Double, label: String
    ) -> SoundArcCritic.Window? {
        guard let window = SoundArcCritic.Window(from: from, to: to, duration: duration, minimum: minimum) else {
            unavailable.append("\(label) is outside or too short on the timeline")
            return nil
        }
        if to > duration + 0.05 {
            let span = window.seconds
            unavailable.append(
                "\(label) ends after the timeline; measured only \(Format.number(span.lowerBound))–\(Format.number(span.upperBound))s"
            )
        }
        return window
    }
}
