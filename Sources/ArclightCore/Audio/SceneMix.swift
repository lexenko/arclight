import AVFoundation
import Foundation

public enum SceneMix {
    public struct Stem: Sendable {
        public var id: String
        public var ref: AudioRef
        public var clip: AudioClip
        public var start: Int
        public var audio: Stereo
        public var isReference: Bool
        public var stemGain: Double = 1
        public var range: Range<Int> { start..<(start + audio.count) }
    }

    public struct Rendered: Sendable {
        public var stems: [Stem]
        public var mix: Stereo
        public var missing: [String]
        public var speech: [ClosedRange<Double>] = []
    }

    static func checkedRender(_ scene: Scene, assets: URL?) throws -> Rendered {
        let result = render(scene, assets: assets)
        guard result.missing.isEmpty else {
            throw ModelError.invalid(
                "Missing or unreadable audio in scene ‘\(scene.id)’ – " + result.missing.joined(separator: ", "))
        }
        return result
    }

    public static func render(
        _ scene: Scene, assets: URL?, retainStems: Bool = true, soloRole: SoundStemRole? = nil,
        audition: (id: String, processed: Stereo)? = nil
    ) -> Rendered {
        var files: [URL: Stereo] = [:]
        var stems: [Stem] = []
        var missing: [String] = []
        let total = Int((scene.duration * Stereo.rate).rounded())
        var bus = Bus(count: total, room: scene.room)
        // Compute speech sidechain from the persistent audible reference BEFORE solo filtering.
        let speech = SoundAudit.speechPhrases(scene, assets: assets)
        let clips = scene.resolvedAudibleClips(soloRole: soloRole)
        for entry in clips {
            let ref = entry.ref
            let source: Stereo?
            // Substitute just the selected performance before placement and the room bus.
            // Other clips may share its file. Never substitute the reference track.
            if let audition, !entry.isReference, ref.id == audition.id {
                source = audition.processed
            } else {
                let url = SceneAudio.url(ref, assets: assets)
                if files[url] == nil { files[url] = try? Stereo.read(url) }
                source = files[url]
            }
            guard let file = source, file.count > 0 else { missing.append(ref.src); continue }
            guard
                let stem = stem(
                    ref, file: file, duration: scene.duration, isRef: entry.isReference, speech: speech,
                    stemGain: entry.stemGain)
            else {
                continue
            }
            bus.add(stem)
            if retainStems { stems.append(stem) }
        }
        return Rendered(stems: stems, mix: bus.finish(), missing: missing, speech: speech)
    }

    /// The full mix and bounded A/B previews use identical dry and room paths.
    struct Bus {
        private let room: RoomSpace?
        private var dry: Stereo
        private var sends: Stereo?

        init(count: Int, room: RoomSpace?) {
            self.room = room
            dry = Stereo(count: count)
            if room != nil { sends = Stereo(count: count) }
        }

        mutating func add(_ stem: Stem) {
            dry.add(stem.audio, at: stem.start)
            guard room != nil else { return }
            let send = Float(RoomBus.effectiveSend(for: stem.ref, isReference: stem.isReference))
            if send > 0 { sends?.add(stem.audio, at: stem.start, gain: send) }
        }

        mutating func finish() -> Stereo {
            if let room, let sends {
                dry.add(RoomBus.renderReturn(sends, room: room))
                self.sends = nil
            }
            return dry
        }
    }

    /// Placement uses this same slice before ducking so attenuation under speech is never made up by auto gain.
    public static func stem(
        _ ref: AudioRef, file: Stereo, duration: Double, isRef: Bool = false,
        speech: [ClosedRange<Double>] = [], stemGain: Double = 1
    ) -> Stem? {
        let clip = AudioClip(
            ref, fileDuration: file.duration, sceneDuration: duration, speech: isRef ? [] : speech)
        guard let range = clip.audibleSamples else { return nil }
        var out = Stereo(count: range.count)
        let rendered = clip.renderSamples(file, in: range, stemGain: stemGain) { frame, left, right in
            out.l[frame - range.lowerBound] = left
            out.r[frame - range.lowerBound] = right
        }
        guard rendered else { return nil }
        return Stem(
            id: isRef ? "audio" : (ref.id ?? ref.src), ref: ref, clip: clip, start: range.lowerBound, audio: out,
            isReference: isRef, stemGain: stemGain)
    }
}

extension SceneMix {
    public static let ceiling = Float(pow(10, -1.5 / 20))

    public static func master(_ mix: Stereo, loudness: Double? = nil) -> Stereo {
        var out = mix
        if let target = loudness {
            let now = Loudness.integrated(Loudness.kWeighted(mix))
            if now > -70 {
                let g = Float(pow(10, min(12, target - now) / 20))
                out.l = vDSPScale(out.l, g); out.r = vDSPScale(out.r, g)
            }
        }
        let n = out.count
        guard n > 0, out.peak > ceiling else { return out }
        let look = 240
        var need = [Float](repeating: 1, count: n)
        for i in 0..<n {
            let p = max(abs(out.l[i]), abs(out.r[i]))
            if p > ceiling { need[i] = ceiling / p }
        }
        var held = [Float](repeating: 1, count: n)
        var deque: [Int] = []
        var head = 0
        for i in 0..<(n + look) {
            if i < n {
                while deque.count > head, need[deque[deque.count - 1]] >= need[i] { deque.removeLast() }
                deque.append(i)
            }
            let centre = i - look
            guard centre >= 0 else { continue }
            while deque.count > head, deque[head] < centre - look { head += 1 }
            if deque.count > head { held[centre] = need[deque[head]] }
        }
        var gain = [Float](repeating: 1, count: n)
        var acc = 0.0
        for i in 0..<n {
            acc += Double(held[min(n - 1, i + look / 2)])
            if i >= look { acc -= Double(held[min(n - 1, i - look + look / 2)]) }
            gain[i] = i >= look - 1 ? Float(acc / Double(look)) : held[i]
            gain[i] = min(gain[i], need[i])
        }
        let release = Float(1 - exp(-1 / (0.08 * Stereo.rate)))
        var g: Float = 1
        for i in 0..<n {
            g = min(gain[i], g + (1 - g) * release)
            out.l[i] *= g; out.r[i] *= g
        }
        return out
    }

    private static func vDSPScale(_ x: [Float], _ g: Float) -> [Float] { x.map { $0 * g } }

    public static func write(_ s: Stereo, to url: URL) throws {
        let fmt = AVAudioFormat(standardFormatWithSampleRate: Stereo.rate, channels: 2)!
        let settings: [String: Any] = [
            AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: Stereo.rate, AVNumberOfChannelsKey: 2,
            AVLinearPCMBitDepthKey: 24, AVLinearPCMIsFloatKey: false, AVLinearPCMIsBigEndianKey: false,
        ]
        let file = try AVAudioFile(
            forWriting: url, settings: settings, commonFormat: .pcmFormatFloat32, interleaved: false)
        guard let buf = AVAudioPCMBuffer(pcmFormat: fmt, frameCapacity: AVAudioFrameCount(max(1, s.count))) else {
            throw RenderError.setup("audio buffer")
        }
        buf.frameLength = AVAudioFrameCount(s.count)
        s.l.withUnsafeBufferPointer { buf.floatChannelData![0].update(from: $0.baseAddress!, count: s.count) }
        s.r.withUnsafeBufferPointer { buf.floatChannelData![1].update(from: $0.baseAddress!, count: s.count) }
        try file.write(from: buf)
    }
}

extension SceneMix {
    public static func preview(
        _ clip: AudioRef, in scene: Scene?, replace: [String] = [], assets: URL?, reusePlacedClip: Bool = false
    ) throws -> URL {
        var c = clip
        // Older pitch cards sometimes contain project-relative paths. Prefer
        // the literal filename when a project actually has a nested assets folder.
        if let assets, c.src.hasPrefix("assets/"), !c.src.contains(".."),
            !FileManager.default.fileExists(atPath: AssetPath.url(c.src, assets: assets).path)
        {
            let relative = String(c.src.dropFirst("assets/".count))
            if !relative.isEmpty, !relative.hasPrefix("/"),
                FileManager.default.fileExists(atPath: AssetPath.url(relative, assets: assets).path)
            {
                c.src = relative
            }
        }
        var s: Scene
        var window: Range<Int>?
        if let scene {
            s = scene
            s.sounds = (s.sounds ?? []).filter { r in !replace.contains(r.id ?? "") }
            if replace.contains("audio") { s.audio = nil }
            // A world card can point to a motif already orchestrated in its draft.
            // Preserve the placed levels and timing while auditioning that mix.
            let placed =
                reusePlacedClip && replace.isEmpty
                ? ((s.sounds ?? []) + [s.audio].compactMap { $0 }).first {
                    AssetPath.url($0.src, assets: assets) == AssetPath.url(c.src, assets: assets)
                } : nil
            if let placed {
                c = placed
            } else {
                c.id = "candidate"
                s.sounds?.append(c)
            }
            // Keep a short world on its original clock, including setup and release.
            if !reusePlacedClip || s.duration > 15 {
                let len = info(c, assets: assets)
                let from = max(0, (c.offset ?? 0) - 2), to = min(s.duration, (c.offset ?? 0) + len + 1.5)
                window = Int(from * Stereo.rate)..<Int(max(from + 0.1, to) * Stereo.rate)
            }
        } else {
            c.offset = 0
            c.id = "candidate"
            s = Scene(id: "preview", duration: max(0.1, info(c, assets: assets)))
            s.sounds = [c]
        }
        let rendered = render(s, assets: assets)
        guard rendered.missing.isEmpty || !rendered.missing.contains(c.src) else {
            throw RenderError.setup("'\(clip.src)' not found in assets/")
        }
        var mix = master(rendered.mix, loudness: reusePlacedClip ? s.loudness : nil)
        if let w = window?.clamped(to: 0..<mix.count), !w.isEmpty {
            mix = mix.slice(w)
        }
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(
            "arclight-preview-\(UUID().uuidString).wav")
        try write(mix, to: url)
        return url
    }

    static func info(_ c: AudioRef, assets: URL?) -> Double {
        let d = SceneAudio.info(SceneAudio.url(c, assets: assets))?.duration ?? 0
        let avail = max(0, d - max(0, c.trim ?? 0))
        if c.loop == true, let len = c.length { return avail > 0 ? max(0, len) : 0 }
        return max(0, min(avail, c.length ?? .infinity))
    }
}
