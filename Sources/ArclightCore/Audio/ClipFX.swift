import AVFoundation
import CryptoKit
import Foundation

public struct ClipFX: Equatable, Sendable {
    public var pitch = 0.0
    public var rate = 1.0
    public var lowpass: Double?
    public var highpass: Double?
    public var reverb = 0.0
    public var space = "hall"
    public var reverse = false
    public var eq: [Double]?
    public var width: Double?
    public var automation: [(Double, Double)] = []

    public static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.pitch == rhs.pitch && lhs.rate == rhs.rate && lhs.lowpass == rhs.lowpass
            && lhs.highpass == rhs.highpass && lhs.reverb == rhs.reverb && lhs.space == rhs.space
            && lhs.reverse == rhs.reverse && lhs.eq == rhs.eq && lhs.width == rhs.width
            && lhs.automation.elementsEqual(rhs.automation, by: ==)
    }

    public static let spaces = ["room", "hall", "plate", "cathedral", "distance"]

    public init?(_ a: AudioRef) {
        if let p = a.pitch, p.isFinite, abs(p) >= 0.01 { pitch = min(24, max(-24, p)) }
        if let r = a.rate, r.isFinite, abs(r - 1) >= 0.005 { rate = min(4, max(0.25, r)) }
        if let f = a.lowpass, f.isFinite, f < 19000 { lowpass = max(40, f) }
        if let f = a.highpass, f.isFinite, f > 20 { highpass = min(12000, f) }
        if let r = a.reverb, r.isFinite, r > 0.005 { reverb = min(1, r) }
        if let s = a.space, Self.spaces.contains(s), s != "distance" || reverb > 0 { space = s }
        reverse = a.reverse == true
        if let g = a.eq, g.count == 3, g.allSatisfy({ $0.isFinite }) {
            let bands = g.map { min(24, max(-24, $0)) }
            if bands.contains(where: { abs($0) >= 0.05 }) { eq = bands }
        }
        if let w = a.width, w.isFinite, abs(w - 1) >= 0.01 { width = min(2, max(0, w)) }
        if let points = a.automation {
            let pairs = points.compactMap { p -> (Double, Double)? in
                guard p.count >= 2, p[0].isFinite, p[1].isFinite else { return nil }
                return (max(0, p[0]), min(8, max(0, p[1])))
            }.sorted { $0.0 < $1.0 }
            if !pairs.isEmpty { automation = pairs }
        }
        if self == Self.none { return nil }
    }

    private init() {}
    private static let none = ClipFX()

    public var tail: Double {
        guard reverb > 0 else { return 0 }
        switch space {
        case "distance": return SourceDistance.tail
        case "room": return 1.0
        case "plate": return 2.0
        case "cathedral": return 6.0
        default: return 3.2
        }
    }

    var key: String {
        let base = String(
            format: "p%.3f r%.3f lp%.0f hp%.0f rv%.3f %@ %@", pitch, rate, lowpass ?? 0, highpass ?? 0, reverb,
            reverb > 0 ? (space == "distance" ? "distance1" : space) : "-", reverse ? "rev" : "fwd")
        let eqKey = eq.map { $0.map { String(format: "%.2f", $0) }.joined(separator: ",") } ?? "-"
        let autoKey = automation.map { String(format: "%.3f:%.3f", $0.0, $0.1) }.joined(separator: ",")
        return base + " eq\(eqKey) w\(width.map { String(format: "%.2f", $0) } ?? "-") a\(autoKey)"
    }

    public func automationGain(at t: Double) -> Double {
        guard let first = automation.first else { return 1 }
        if t <= first.0 { return first.1 }
        for k in 1..<automation.count {
            let (t1, g1) = automation[k]
            if t <= t1 {
                let (t0, g0) = automation[k - 1]
                let x = t1 > t0 ? (t - t0) / (t1 - t0) : 1
                return g0 + (g1 - g0) * x
            }
        }
        return automation[automation.count - 1].1
    }

    private static let lock = NSLock()
    private static var known: [String: URL] = [:]

    public static var cacheFolder: URL {
        FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent(AppPaths.folderName).appendingPathComponent("fx")
    }

    public func processed(_ source: URL) -> URL? {
        let stamp =
            ((try? FileManager.default.attributesOfItem(atPath: source.path)[.modificationDate]) as? Date)?
            .timeIntervalSince1970 ?? 0
        let key = "\(source.standardizedFileURL.path)|\(stamp)|\(self.key)"
        Self.lock.lock()
        if let u = Self.known[key], FileManager.default.fileExists(atPath: u.path) { Self.lock.unlock(); return u }
        Self.lock.unlock()
        let hash = SHA256.hash(data: Data(key.utf8)).prefix(12).map { String(format: "%02x", $0) }.joined()
        let base = source.deletingPathExtension().lastPathComponent
        let out = Self.cacheFolder.appendingPathComponent("\(base)-\(hash).caf")
        if !FileManager.default.fileExists(atPath: out.path) {
            do { try render(source, to: out) } catch { return nil }
        }
        Self.lock.lock(); Self.known[key] = out; Self.lock.unlock()
        return out
    }

    public func render(_ source: URL, to out: URL) throws {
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

        let engine = AVAudioEngine()
        let player = AVAudioPlayerNode()
        engine.attach(player)
        var chain: [AVAudioNode] = [player]
        var latency = 0.0
        if pitch != 0 || rate != 1 {
            let u = AVAudioUnitTimePitch()
            u.pitch = Float(pitch * 100)
            u.rate = Float(rate)
            u.overlap = 16
            chain.append(u)
        }
        let hasToneEQ = eq != nil
        if lowpass != nil || highpass != nil || hasToneEQ {
            let filterBands = (lowpass != nil || highpass != nil) ? 4 : 0
            let unit = AVAudioUnitEQ(numberOfBands: filterBands + (hasToneEQ ? 3 : 0))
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
            chain.append(unit)
        }
        var distance = space == "distance" ? SourceDistance(rate: fmt.sampleRate, amount: reverb) : nil
        if reverb > 0 && distance == nil {
            let u = AVAudioUnitReverb()
            u.loadFactoryPreset(
                space == "room"
                    ? .mediumRoom : space == "plate" ? .plate : space == "cathedral" ? .cathedral : .largeHall)
            u.wetDryMix = Float(reverb * 100)
            chain.append(u)
        }
        for n in chain.dropFirst() { engine.attach(n) }
        chain.append(engine.mainMixerNode)
        for (a, b) in zip(chain, chain.dropFirst()) { engine.connect(a, to: b, format: fmt) }
        let block: AVAudioFrameCount = 4096
        try engine.enableManualRenderingMode(.offline, format: fmt, maximumFrameCount: block)
        try engine.start()
        defer { engine.stop() }
        player.scheduleBuffer(input, at: nil)
        player.play()
        for n in chain { if let u = n as? AVAudioUnitTimePitch { latency += u.latency } }
        var skip = Int(latency * fmt.sampleRate)
        let wanted = Int(Double(total) / rate) + Int(tail * fmt.sampleRate)

        try FileManager.default.createDirectory(at: out.deletingLastPathComponent(), withIntermediateDirectories: true)
        let tmp = out.deletingLastPathComponent().appendingPathComponent(".\(UUID().uuidString).caf")
        defer { try? FileManager.default.removeItem(at: tmp) }
        do {
            var settings = fmt.settings
            // AVAudioFile accepts planar buffers but requires interleaved storage on disk.
            settings[AVLinearPCMIsNonInterleaved] = false
            let writer = try AVAudioFile(
                forWriting: tmp, settings: settings, commonFormat: fmt.commonFormat, interleaved: fmt.isInterleaved)
            guard let buf = AVAudioPCMBuffer(pcmFormat: engine.manualRenderingFormat, frameCapacity: block) else {
                throw RenderError.setup("fx buffer")
            }
            let post = width != nil || !automation.isEmpty || distance != nil
            var written = 0, idle = 0
            while written < wanted {
                let status = try engine.renderOffline(block, to: buf)
                guard status == .success else {
                    idle += 1
                    if status == .error || idle > 1000 { throw RenderError.setup("fx render failed") }
                    continue
                }
                var from = 0, n = Int(buf.frameLength)
                if skip > 0 { let s = min(skip, n); from = s; n -= s; skip -= s }
                n = min(n, wanted - written)
                guard n > 0 else { continue }
                if post, let d = buf.floatChannelData {
                    for i in 0..<n {
                        let idx = from + i
                        var l = d[0][idx], r = d[1][idx]
                        if let pair = distance?.process(l, r) { (l, r) = pair }
                        if let w = width {
                            let m = (l + r) * 0.5, s = (l - r) * 0.5
                            l = m + Float(w) * s; r = m - Float(w) * s
                        }
                        if !automation.isEmpty {
                            let g = Float(automationGain(at: Double(written + i) / fmt.sampleRate))
                            l *= g; r *= g
                        }
                        d[0][idx] = l; d[1][idx] = r
                    }
                }
                if from > 0 || n < Int(buf.frameLength) {
                    guard let part = AVAudioPCMBuffer(pcmFormat: buf.format, frameCapacity: AVAudioFrameCount(n)) else {
                        throw RenderError.setup("fx buffer")
                    }
                    part.frameLength = AVAudioFrameCount(n)
                    if let src = buf.floatChannelData, let dst = part.floatChannelData {
                        for c in 0..<Int(buf.format.channelCount) { dst[c].update(from: src[c] + from, count: n) }
                    }
                    try writer.write(from: part)
                } else {
                    try writer.write(from: buf)
                }
                written += n
            }
        }
        try? FileManager.default.removeItem(at: out)
        try FileManager.default.moveItem(at: tmp, to: out)
    }
}
