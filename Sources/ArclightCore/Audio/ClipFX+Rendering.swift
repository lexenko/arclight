import AVFoundation
import Foundation

extension ClipFX {
    public func render(_ source: URL, to out: URL) throws {
        guard (0.25...4).contains(rate), (-24...24).contains(pitch), eq == nil || eq?.count == 3 else {
            throw RenderError.setup("invalid clip effect settings")
        }
        let input = try stereoInput(source)
        let engine = AVAudioEngine()
        let player = AVAudioPlayerNode()
        let timePitch = connect(player, to: engine, format: input.format)
        let block: AVAudioFrameCount = 4096
        try engine.enableManualRenderingMode(.offline, format: input.format, maximumFrameCount: block)
        try engine.start()
        defer { engine.stop() }
        player.scheduleBuffer(input, at: nil)
        player.play()

        let sampleRate = input.format.sampleRate
        let latency = Int((timePitch?.latency ?? 0) * sampleRate)
        let wanted = Int(Double(input.frameLength) / rate) + Int(tail * sampleRate)
        try FileInstall.replace(out, fileExtension: "caf") { stage in
            try write(engine, to: stage, latency: latency, frames: wanted)
        }
    }

    private func stereoInput(_ source: URL) throws -> AVAudioPCMBuffer {
        let file = try AVAudioFile(forReading: source)
        let src = file.processingFormat
        guard let read = try AudioFiles.readAll(file) else {
            throw RenderError.setup("empty audio: \(source.lastPathComponent)")
        }
        let total = read.frameLength
        guard let fmt = AVAudioFormat(standardFormatWithSampleRate: src.sampleRate, channels: 2),
            let input = AVAudioPCMBuffer(pcmFormat: fmt, frameCapacity: total), let from = read.floatChannelData,
            let to = input.floatChannelData
        else { throw RenderError.setup("fx buffer") }
        let n = Int(read.frameLength)
        input.frameLength = read.frameLength
        let right = src.channelCount > 1 ? 1 : 0
        if reverse {
            for i in 0..<n { to[0][i] = from[0][n - 1 - i]; to[1][i] = from[right][n - 1 - i] }
        } else {
            to[0].update(from: from[0], count: n)
            to[1].update(from: from[right], count: n)
        }
        return input
    }

    private func connect(
        _ player: AVAudioPlayerNode, to engine: AVAudioEngine, format fmt: AVAudioFormat
    ) -> AVAudioUnitTimePitch? {
        engine.attach(player)
        var chain: [AVAudioNode] = [player]
        var timePitch: AVAudioUnitTimePitch?
        if pitch != 0 || rate != 1 {
            let u = AVAudioUnitTimePitch()
            u.pitch = Float(pitch * 100)
            u.rate = Float(rate)
            u.overlap = 16
            chain.append(u)
            timePitch = u
        }
        if let unit = equalizer() { chain.append(unit) }
        if reverb > 0 && space != "distance" {
            let unit = AVAudioUnitReverb()
            switch space {
            case "room": unit.loadFactoryPreset(.mediumRoom)
            case "plate": unit.loadFactoryPreset(.plate)
            case "cathedral": unit.loadFactoryPreset(.cathedral)
            default: unit.loadFactoryPreset(.largeHall)
            }
            unit.wetDryMix = Float(reverb * 100)
            chain.append(unit)
        }
        for node in chain.dropFirst() { engine.attach(node) }
        chain.append(engine.mainMixerNode)
        for (a, b) in zip(chain, chain.dropFirst()) { engine.connect(a, to: b, format: fmt) }
        return timePitch
    }

    private func equalizer() -> AVAudioUnitEQ? {
        guard lowpass != nil || highpass != nil || eq != nil else { return nil }
        let filterBands = (lowpass != nil || highpass != nil) ? 4 : 0
        let unit = AVAudioUnitEQ(numberOfBands: filterBands + (eq == nil ? 0 : 3))
        for i in 0..<filterBands {
            let band = unit.bands[i]
            let f = i < 2 ? highpass : lowpass
            band.filterType = i < 2 ? .highPass : .lowPass
            band.frequency = Float(f ?? 1000)
            band.bypass = f == nil
        }
        if let g = eq {
            let specs: [(AVAudioUnitEQFilterType, Float)] = [
                (.lowShelf, 120), (.parametric, 1000), (.highShelf, 6500),
            ]
            for (j, spec) in specs.enumerated() {
                let band = unit.bands[filterBands + j]
                band.filterType = spec.0
                band.frequency = spec.1
                band.gain = Float(g[j])
                band.bandwidth = 1.0
                band.bypass = abs(g[j]) < 0.05
            }
        }
        return unit
    }

    private func write(_ engine: AVAudioEngine, to url: URL, latency: Int, frames wanted: Int) throws {
        let fmt = engine.manualRenderingFormat
        let block = engine.manualRenderingMaximumFrameCount
        var settings = fmt.settings
        // AVAudioFile accepts planar buffers but requires interleaved storage on disk.
        settings[AVLinearPCMIsNonInterleaved] = false
        let writer = try AVAudioFile(
            forWriting: url, settings: settings, commonFormat: fmt.commonFormat, interleaved: fmt.isInterleaved)
        guard let buffer = AVAudioPCMBuffer(pcmFormat: fmt, frameCapacity: block) else {
            throw RenderError.setup("fx buffer")
        }
        var distance = space == "distance" ? SourceDistance(rate: fmt.sampleRate, amount: reverb) : nil
        var written = 0, skip = latency, next = 0, idle = 0
        while written < wanted {
            let status = try engine.renderOffline(block, to: buffer)
            guard status == .success, buffer.frameLength > 0 else {
                idle += 1
                if status == .error || idle > 1000 { throw RenderError.setup("fx render failed") }
                continue
            }
            idle = 0
            let from = min(skip, Int(buffer.frameLength))
            skip -= from
            let count = min(Int(buffer.frameLength) - from, wanted - written)
            guard count > 0 else { continue }
            try process(
                buffer, range: from..<(from + count), written: written, distance: &distance, next: &next)
            try writer.write(from: buffer)
            written += count
        }
    }

    /// Compact the first partial block while applying the post chain. Reading
    /// ahead of the write position keeps this safe when trimming latency.
    private func process(
        _ buffer: AVAudioPCMBuffer, range: Range<Int>, written: Int, distance: inout SourceDistance?, next: inout Int
    ) throws {
        defer { buffer.frameLength = AVAudioFrameCount(range.count) }
        guard range.lowerBound != 0 || width != nil || !automation.isEmpty || distance != nil else { return }
        guard let data = buffer.floatChannelData else { throw RenderError.setup("fx buffer") }
        let sampleRate = buffer.format.sampleRate
        for (i, index) in range.enumerated() {
            var l = data[0][index], r = data[1][index]
            if let pair = distance?.process(l, r) { (l, r) = pair }
            if let w = width {
                let mid = (l + r) * 0.5, side = (l - r) * 0.5
                l = mid + Float(w) * side
                r = mid - Float(w) * side
            }
            if !automation.isEmpty {
                let g = Float(automationGain(at: Double(written + i) / sampleRate, next: &next))
                l *= g
                r *= g
            }
            data[0][i] = l
            data[1][i] = r
        }
    }
}
