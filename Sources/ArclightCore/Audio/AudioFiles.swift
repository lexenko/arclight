import AVFoundation
import Foundation

public enum AudioFiles {
    public static let readable: Set<String> = ["wav", "mp3", "m4a", "aac", "aif", "aiff", "caf", "flac"]
    static let maxBytes = 60 * 1024 * 1024

    public static func sniff(_ d: Data) -> String? {
        func at(_ o: Int, _ s: String) -> Bool {
            d.count >= o + s.count && d.subdata(in: o..<(o + s.count)) == Data(s.utf8)
        }
        if at(0, "RIFF") && at(8, "WAVE") { return "wav" }
        if at(0, "FORM") && (at(8, "AIFF") || at(8, "AIFC")) { return "aiff" }
        if at(0, "fLaC") { return "flac" }
        if at(0, "caff") { return "caf" }
        if at(4, "ftyp") { return "m4a" }
        if at(0, "ID3") { return "mp3" }
        if d.count > 2, d[0] == 0xFF, d[1] & 0xE0 == 0xE0 { return d[1] & 0x06 == 0 ? "aac" : "mp3" }
        return nil
    }

    public static func slug(_ s: String) -> String { Naming.slug(Naming.latin(s), maxWords: 4, fallback: "sound") }

    public static func write(_ data: Data, base: String, store: ProjectStore) throws -> String {
        try write(data, base: base, store: store, credit: nil)
    }

    static func write(_ data: Data, base: String, store: ProjectStore, credit: String?) throws -> String {
        guard data.count <= maxBytes else { throw ImageAIError.failed("the sound file is too big (over 60 MB)") }
        guard let ext = sniff(data) else {
            throw ImageAIError.failed("that isn't a sound file Arclight can play (wav, mp3, m4a, aiff, flac)")
        }
        func record(_ asset: String) throws {
            if let credit { try appendCredit(store, asset: asset, line: credit) }
        }
        return try store.createAsset(name: base + "." + ext, onInstall: record) { url in
            try data.write(to: url, options: .withoutOverwriting)
            guard let info = SceneAudio.info(url), info.duration > 0 else {
                throw ImageAIError.failed("the sound came back unreadable")
            }
        }
    }

    public static func writeWAV(_ samples: [Float], sampleRate: Double, to url: URL) throws {
        let fmt = AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: 1)!
        let settings: [String: Any] = [
            AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: sampleRate, AVNumberOfChannelsKey: 1,
            AVLinearPCMBitDepthKey: 16, AVLinearPCMIsFloatKey: false, AVLinearPCMIsBigEndianKey: false,
        ]
        let file = try AVAudioFile(
            forWriting: url, settings: settings, commonFormat: .pcmFormatFloat32, interleaved: false)
        guard let buf = AVAudioPCMBuffer(pcmFormat: fmt, frameCapacity: AVAudioFrameCount(max(1, samples.count)))
        else { throw ImageAIError.failed("audio buffer") }
        buf.frameLength = AVAudioFrameCount(samples.count)
        samples.withUnsafeBufferPointer { src in
            buf.floatChannelData![0].update(from: src.baseAddress!, count: samples.count)
        }
        try file.write(from: buf)
    }

    public static func readAll(_ input: AVAudioFile) throws -> AVAudioPCMBuffer? {
        // Even seeking to zero can raise an ObjC exception on a short FLAC.
        let f: AVAudioFile
        if input.fileFormat.streamDescription.pointee.mFormatID == kAudioFormatFLAC {
            f = try AVAudioFile(forReading: input.url)
        } else {
            f = input
            f.framePosition = 0
        }
        let fmt = f.processingFormat
        guard let total = AVAudioFrameCount(exactly: f.length) else { return nil }
        guard total > 0, let out = AVAudioPCMBuffer(pcmFormat: fmt, frameCapacity: total),
            let chunk = AVAudioPCMBuffer(pcmFormat: fmt, frameCapacity: min(total, 1 << 16)),
            let dst = out.floatChannelData
        else { return nil }
        var done: AVAudioFrameCount = 0
        while done < total {
            try f.read(into: chunk, frameCount: min(chunk.frameCapacity, total - done))
            let n = chunk.frameLength
            guard n > 0, let src = chunk.floatChannelData else { break }
            for c in 0..<Int(fmt.channelCount) { (dst[c] + Int(done)).update(from: src[c], count: Int(n)) }
            done += n
        }
        out.frameLength = done
        return done > 0 ? out : nil
    }

    // AVAudioFile reports zero frames for some movie containers (mp4/mov); fall back to AVAssetReader.
    static func decode(_ url: URL) throws -> AVAudioPCMBuffer {
        if let f = try? AVAudioFile(forReading: url), let buf = try? readAll(f) { return buf }
        return try decodeAsset(url)
    }

    static func decodeAsset(_ url: URL) throws -> AVAudioPCMBuffer {
        let name = url.lastPathComponent
        let asset = AVURLAsset(url: url)
        let track = try blocking { () -> AVAssetTrack in
            guard let t = try await asset.loadTracks(withMediaType: .audio).first else {
                throw ImageAIError.failed("no audio track in '\(name)'")
            }
            return t
        }
        let reader = try AVAssetReader(asset: asset)
        let out = AVAssetReaderTrackOutput(
            track: track,
            outputSettings: [
                AVFormatIDKey: kAudioFormatLinearPCM, AVLinearPCMBitDepthKey: 32,
                AVLinearPCMIsFloatKey: true, AVLinearPCMIsBigEndianKey: false,
                AVLinearPCMIsNonInterleaved: false,
            ])
        guard reader.canAdd(out) else { throw ImageAIError.failed("can't decode audio from '\(name)'") }
        reader.add(out)
        guard reader.startReading() else { throw ImageAIError.failed("can't decode audio from '\(name)'") }
        var pcm: [Float] = []
        var rate = 0.0, channels = 0
        while let sbuf = out.copyNextSampleBuffer() {
            let frames = CMSampleBufferGetNumSamples(sbuf)
            guard frames > 0, let bb = CMSampleBufferGetDataBuffer(sbuf) else { continue }
            if channels == 0 {
                guard let fd = CMSampleBufferGetFormatDescription(sbuf),
                    let asbd = CMAudioFormatDescriptionGetStreamBasicDescription(fd)?.pointee,
                    asbd.mSampleRate > 0, asbd.mChannelsPerFrame > 0
                else { throw ImageAIError.failed("can't decode audio from '\(name)'") }
                rate = asbd.mSampleRate
                channels = Int(asbd.mChannelsPerFrame)
            }
            let bytes = CMBlockBufferGetDataLength(bb)
            guard bytes == frames * channels * MemoryLayout<Float>.stride else {
                throw ImageAIError.failed("can't decode audio from '\(name)'")
            }
            var row = [Float](repeating: 0, count: frames * channels)
            let ok = row.withUnsafeMutableBytes {
                CMBlockBufferCopyDataBytes(bb, atOffset: 0, dataLength: bytes, destination: $0.baseAddress!)
            }
            guard ok == kCMBlockBufferNoErr else { throw ImageAIError.failed("can't decode audio from '\(name)'") }
            pcm.append(contentsOf: row)
        }
        guard reader.status == .completed else { throw ImageAIError.failed("can't decode audio from '\(name)'") }
        let frames = channels > 0 ? pcm.count / channels : 0
        guard rate > 0, frames > 0, frames <= Int(AVAudioFrameCount.max),
            let fmt = AVAudioFormat(standardFormatWithSampleRate: rate, channels: AVAudioChannelCount(channels)),
            let buf = AVAudioPCMBuffer(pcmFormat: fmt, frameCapacity: AVAudioFrameCount(frames)),
            let dst = buf.floatChannelData
        else { throw ImageAIError.failed("no audio could be decoded from '\(name)'") }
        buf.frameLength = AVAudioFrameCount(frames)
        for c in 0..<channels {
            for i in 0..<frames { dst[c][i] = pcm[i * channels + c] }
        }
        return buf
    }

    public static func mono(_ url: URL, rate: Double? = nil) throws -> (samples: [Float], rate: Double) {
        mono(try decode(url), rate: rate)
    }

    static func mono(_ buf: AVAudioPCMBuffer, rate: Double?) -> (samples: [Float], rate: Double) {
        let fmt = buf.format
        let ch = Int(fmt.channelCount), len = Int(buf.frameLength)
        var out = [Float](repeating: 0, count: len)
        if let data = buf.floatChannelData {
            for c in 0..<ch {
                let p = data[c]
                for i in 0..<len { out[i] += p[i] / Float(ch) }
            }
        }
        guard let rate, rate > 0, rate < fmt.sampleRate else { return (out, fmt.sampleRate) }
        let step = fmt.sampleRate / rate
        let m = Int(Double(len) * rate / fmt.sampleRate)
        guard m > 0 else { return (out, fmt.sampleRate) }
        var down = [Float](repeating: 0, count: m)
        for i in 0..<m {
            let a = Int(Double(i) * step), b = min(len, Int(Double(i + 1) * step))
            var s: Float = 0
            for j in a..<max(a + 1, b) where j < len { s += out[j] }
            down[i] = s / Float(max(1, b - a))
        }
        return (down, rate)
    }

    /// Best-effort updates for already published files. Library imports use the
    /// throwing path above so a failed credit cannot leave an uncredited asset.
    public static func credit(_ store: ProjectStore, asset: String, line: String) {
        try? store.coordinated { try appendCredit(store, asset: asset, line: line) }
    }

    /// Caller holds the project writer lock. Only a missing file permits a new
    /// header. Never overwrite unreadable notes or follow a credit-file link.
    private static func appendCredit(_ store: ProjectStore, asset: String, line: String) throws {
        let u = store.assetsURL.appendingPathComponent("CREDITS.md")
        var s: String
        do {
            let attributes = try FileManager.default.attributesOfItem(atPath: u.path)
            guard attributes[.type] as? FileAttributeType == .typeRegular else {
                throw ModelError.invalid("assets/CREDITS.md must be a regular file.")
            }
            s = try String(contentsOf: u, encoding: .utf8)
        } catch let error as CocoaError where error.code == .fileReadNoSuchFile {
            s =
                "# Credits\n\nSounds and music from other people used in this project. Credit them where the video is published.\n\n"
        }
        let entry = "- \(asset): \(line)\n"
        guard !s.contains(entry) else { return }
        if !s.hasSuffix("\n") { s += "\n" }
        s += entry
        try s.write(to: u, atomically: true, encoding: .utf8)
    }
}

extension ProjectStore {
    /// Resolve audio inputs for the editor and MCP through the same project boundary.
    public func audioAssetURL(_ src: String) throws -> URL {
        guard !src.isEmpty, !src.contains("://"), !src.hasPrefix("/"), !src.hasPrefix("~"),
            !src.contains("\0")
        else {
            throw ModelError.invalid("src must be an audio file inside assets/, not a path or URL")
        }
        let parts = src.split(separator: "/", omittingEmptySubsequences: false)
        guard !parts.isEmpty, !parts.contains(where: { $0.isEmpty || $0 == "." || $0 == ".." }) else {
            throw ModelError.invalid("src must stay inside assets/")
        }
        let assets = assetsURL
        let candidate = assets.appendingPathComponent(src)
        let resolved = URL(fileURLWithPath: PathGuard.resolvedPath(candidate))
        guard PathGuard.isInside(assets, root: url), PathGuard.isInside(candidate, root: assets),
            PathGuard.isInside(resolved, root: assets)
        else {
            throw ModelError.invalid("src '\(src)' must stay inside assets/")
        }
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: resolved.path, isDirectory: &isDirectory), !isDirectory.boolValue
        else {
            throw ModelError.invalid("'\(src)' not found in assets/")
        }
        guard AudioFiles.readable.contains(resolved.pathExtension.lowercased()) else {
            throw ModelError.invalid("'\(src)' isn't a supported audio file (wav, mp3, m4a, aac, aif, aiff, caf, flac)")
        }
        return resolved
    }
}
