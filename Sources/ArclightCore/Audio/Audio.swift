import AVFoundation
import Foundation

public enum SceneAudio {
    public static func url(_ a: AudioRef, assets: URL?) -> URL {
        let src = AssetPath.url(a.src, assets: assets)
        return ClipFX(a)?.processed(src) ?? src
    }

    public struct Info: Equatable, Sendable {
        public var duration: Double
        public var sampleRate: Double
        public var channels: Int
    }

    public static func info(_ url: URL) -> Info? {
        guard let f = try? AVAudioFile(forReading: url) else { return nil }
        let fmt = f.processingFormat
        return Info(
            duration: Double(f.length) / fmt.sampleRate, sampleRate: fmt.sampleRate, channels: Int(fmt.channelCount))
    }

    public static func warm(_ scene: Scene, assets: URL?) {
        DispatchQueue.global(qos: .utility).async { _ = speech(scene, assets: assets) }
    }

    package static func needsSpeech(_ scene: Scene) -> Bool {
        (scene.sounds ?? []).contains { ($0.duck ?? 0) > 0 && $0.mute != true }
    }

    public static func speech(_ scene: Scene, assets: URL?) -> [ClosedRange<Double>] {
        guard needsSpeech(scene) else { return [] }
        return SoundAudit.speechPhrases(scene, assets: assets)
    }

    private static let peakCache = AudioAnalysisCache<[Float]>()

    public static func peaks(_ url: URL, buckets: Int) -> [Float] {
        guard buckets > 0 else { return [] }
        return peakCache.value(for: url, buckets: buckets) { readPeaks(url, buckets: buckets) } ?? []
    }

    private static func readPeaks(_ url: URL, buckets: Int) -> [Float]? {
        guard let f = try? AVAudioFile(forReading: url), f.length > 0 else { return nil }
        let fmt = f.processingFormat
        let total = f.length
        var peaks = [Float](repeating: 0, count: buckets)
        let chunk: AVAudioFrameCount = 65536
        guard let buf = AVAudioPCMBuffer(pcmFormat: fmt, frameCapacity: chunk) else { return nil }
        var pos: AVAudioFramePosition = 0
        while pos < total {
            buf.frameLength = 0
            guard (try? f.read(into: buf, frameCount: min(chunk, AVAudioFrameCount(total - pos)))) != nil,
                buf.frameLength > 0,
                let data = buf.floatChannelData
            else { break }
            let n = Int(buf.frameLength)
            for ch in 0..<Int(fmt.channelCount) {
                let p = data[ch]
                for i in 0..<n {
                    let b = min(buckets - 1, Int((Double(pos) + Double(i)) / Double(total) * Double(buckets)))
                    let v = abs(p[i])
                    if v > peaks[b] { peaks[b] = v }
                }
            }
            pos += AVAudioFramePosition(n)
        }
        return peaks
    }

    public struct Placement: Equatable, Sendable {
        public var fileStart: Double
        public var at: Double
        public var length: Double
    }

    public static func placement(_ a: AudioRef, fileDuration: Double, sceneDuration: Double) -> Placement? {
        let trim = max(0, a.trim ?? 0)
        var start = trim, at = a.offset ?? 0
        if at < 0 { start -= at; at = 0 }
        var avail = fileDuration - start
        if let l = a.length { avail = min(avail, l - (start - trim)) }
        let length = min(avail, sceneDuration - at)
        return length > 0.01 ? Placement(fileStart: start, at: at, length: length) : nil
    }
}
