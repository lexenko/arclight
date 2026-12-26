import Accelerate

extension Stereo {
    /// The source may start before this buffer or extend beyond either end.
    /// Keep the overlap math identical for full renders and isolated measurements.
    mutating func add(_ source: Stereo, at start: Int = 0, gain: Float = 1) {
        guard start < count, start > -source.count else { return }
        let inputStart = max(0, -start)
        let outputStart = max(0, start)
        let frames = min(count - outputStart, source.count - inputStart)
        guard frames > 0 else { return }
        func addChannel(_ input: [Float], to output: inout [Float]) {
            guard inputStart + frames <= input.count, outputStart + frames <= output.count else { return }
            if gain != 1 {
                // Multiply before adding, preserving the rounding of the room bus.
                for i in 0..<frames { output[outputStart + i] += input[inputStart + i] * gain }
                return
            }
            input.withUnsafeBufferPointer { samples in
                output.withUnsafeMutableBufferPointer { buffer in
                    guard let src = samples.baseAddress, let dst = buffer.baseAddress else { return }
                    // vDSP supports an in-place sum. Both ranges were clipped above.
                    vDSP_vadd(src + inputStart, 1, dst + outputStart, 1, dst + outputStart, 1, vDSP_Length(frames))
                }
            }
        }
        addChannel(source.l, to: &l)
        addChannel(source.r, to: &r)
    }

    mutating func applyGain(_ gain: Float) {
        guard gain != 1 else { return }
        func scale(_ samples: inout [Float]) {
            guard !samples.isEmpty else { return }
            samples.withUnsafeMutableBufferPointer { buffer in
                guard let start = buffer.baseAddress else { return }
                var factor = gain
                vDSP_vsmul(start, 1, &factor, start, 1, vDSP_Length(buffer.count))
            }
        }
        scale(&l)
        scale(&r)
    }

    func slice(_ range: Range<Int>) -> Stereo {
        let region = range.clamped(to: 0..<count)
        if region.count == count { return self }
        return Stereo(l: Array(l[region]), r: Array(r[region]))
    }

    /// Pad with silence or truncate at an absolute frame boundary.
    func resized(to frames: Int) -> Stereo {
        if count >= frames { return slice(0..<frames) }
        var result = Stereo(count: frames)
        result.l.replaceSubrange(0..<count, with: l)
        result.r.replaceSubrange(0..<count, with: r)
        return result
    }
}
