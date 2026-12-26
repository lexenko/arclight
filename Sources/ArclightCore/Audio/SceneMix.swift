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
        var mix = Stereo(count: total)
        let room = scene.room
        var sendBus = room != nil ? Stereo(count: total) : nil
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
            for i in 0..<stem.audio.count {
                mix.l[stem.start + i] += stem.audio.l[i]
                mix.r[stem.start + i] += stem.audio.r[i]
            }
            if room != nil {
                let send = Float(RoomBus.effectiveSend(for: ref, isReference: entry.isReference))
                if send > 0 {
                    for i in 0..<stem.audio.count {
                        sendBus!.l[stem.start + i] += stem.audio.l[i] * send
                        sendBus!.r[stem.start + i] += stem.audio.r[i] * send
                    }
                }
            }
            if retainStems { stems.append(stem) }
        }
        if let room, let sendBus {
            let wet = RoomBus.renderReturn(sendBus, room: room)
            for i in 0..<total {
                mix.l[i] += wet.l[i]
                mix.r[i] += wet.r[i]
            }
        }
        return Rendered(stems: stems, mix: mix, missing: missing, speech: speech)
    }

    /// Placement uses this same slice before ducking so attenuation under speech is never made up by auto gain.
    public static func stem(
        _ ref: AudioRef, file: Stereo, duration: Double, isRef: Bool = false,
        speech: [ClosedRange<Double>] = [], stemGain: Double = 1
    ) -> Stem? {
        let total = Int((duration * Stereo.rate).rounded())
        let clip = AudioClip(
            ref, fileDuration: file.duration, sceneDuration: duration, speech: isRef ? [] : speech)
        let pan = clip.panGains
        let a = Int((clip.audibleStart * Stereo.rate).rounded())
        let b = min(total, Int((clip.audibleEnd * Stereo.rate).rounded()))
        guard b > a else { return nil }
        var out = Stereo(count: b - a)
        let applyStem = abs(stemGain - 1) > 1e-9
        let stemFactor = Float(stemGain)
        if clip.isLooped {
            let trimSamples = max(0, min(file.count, Int((clip.trim * Stereo.rate).rounded())))
            guard file.count > trimSamples else { return nil }
            let fadeSamples = Int((clip.effectiveLoopFade * Stereo.rate).rounded())
            let relStart = max(0, Int(((clip.audibleStart - clip.offset) * Stereo.rate).rounded()))
            for i in 0..<(b - a) {
                let s = AudioClip.sampleLooped(
                    file, trimSamples: trimSamples, sampleIndex: relStart + i, fadeSamples: fadeSamples)
                let g = Float(clip.envelope(at: Double(a + i) / Stereo.rate))
                let l = s.l * g * Float(pan.l)
                let r = s.r * g * Float(pan.r)
                out.l[i] = applyStem ? l * stemFactor : l
                out.r[i] = applyStem ? r * stemFactor : r
            }
        } else {
            let filePos = Int((clip.filePosition(at: clip.audibleStart) * Stereo.rate).rounded())
            for i in 0..<(b - a) {
                let j = filePos + i
                guard j >= 0, j < file.count else { continue }
                let g = Float(clip.envelope(at: Double(a + i) / Stereo.rate))
                let l = file.l[j] * g * Float(pan.l)
                let r = file.r[j] * g * Float(pan.r)
                out.l[i] = applyStem ? l * stemFactor : l
                out.r[i] = applyStem ? r * stemFactor : r
            }
        }
        return Stem(
            id: isRef ? "audio" : (ref.id ?? ref.src), ref: ref, clip: clip, start: a, audio: out,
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
            mix = Stereo(l: Array(mix.l[w]), r: Array(mix.r[w]))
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

public struct MixReport: Sendable {
    public struct Row: Sendable {
        public var id: String
        public var src: String
        public var from: Double
        public var to: Double
        public var peakAt: Double
        public var level: Double
        public var rest: Double
        public var reference: Double?
        public var isReference: Bool
        public var marker: String?
        public var speechOverlap: Double = 0
        public var overVoice: Double?
        public var duck: Double = 0
        public var stemGain: Double = 1
    }

    var listeningNote: String?
    public var duration: Double
    public var lufs: Double
    public var truePeakDB: Double
    public var truePeakAt: Double
    public var referenceLufs: Double?
    public var rows: [Row]
    public var warnings: [String]
    public var masteredLufs: Double?
    public var masteredTruePeakDB: Double?
    public var masterTarget: Double?
    public var masterLimited = false
    public var masterClippedSamples = 0

    public static func make(
        _ scene: Scene, rendered r: SceneMix.Rendered, from: Double? = nil, to: Double? = nil
    ) -> MixReport {
        let kMix = Loudness.kWeighted(r.mix)
        let tp = Loudness.truePeak(r.mix)
        let mastered = SceneMix.master(r.mix, loudness: scene.loudness)
        let masteredLufs = Loudness.integrated(Loudness.kWeighted(mastered)).rounded(places: 1)
        let masteredTP = Loudness.truePeak(mastered)
        let limited = r.mix.peak > SceneMix.ceiling
        var clippedSamples = 0
        if limited {
            for i in 0..<r.mix.count where max(abs(r.mix.l[i]), abs(r.mix.r[i])) > SceneMix.ceiling {
                clippedSamples += 1
            }
        }
        var warnings: [String] = r.missing.map { "'\($0)' not found in assets/ — it is silent" }
        var refK: Stereo?
        var refLufs: Double?
        if let ref = r.stems.first(where: \.isReference) {
            var placed = Stereo(count: r.mix.count)
            placed.l.replaceSubrange(ref.range, with: ref.audio.l)
            placed.r.replaceSubrange(ref.range, with: ref.audio.r)
            let k = Loudness.kWeighted(placed)
            refK = k
            refLufs = Loudness.integrated(k)
        }
        // Individually quiet layers can add up under narration. Compare the actual post-duck
        // sum against the reference in the same voiced windows, excluding pauses.
        if let refK, scene.audio?.role == "voice", r.stems.count > 2, !r.speech.isEmpty,
            let worst = SoundAudit.backgroundCompetition(mix: kMix, voice: refK, speech: r.speech, from: from, to: to)
        {
            warnings.append(
                "Combined background reaches \(Format.number(worst.delta)) LU vs narration near \(Format.number(worst.time))s. Check intelligibility there and thin competing layers."
            )
        }
        let win = Int(0.4 * Stereo.rate)
        var rows: [Row] = []
        for stem in r.stems {
            let from0 = Double(stem.start) / Stereo.rate, to0 = Double(stem.range.upperBound) / Stereo.rate
            if let from, to0 < from { continue }
            if let to, from0 > to { continue }
            let k = Loudness.kWeighted(stem.audio)
            let ov =
                stem.isReference
                ? SoundAudit.Overlap(seconds: 0, overVoice: nil)
                : SoundAudit.overlap(
                    start: stem.start, range: stem.range, k: k, speech: r.speech, voiceK: refK)
            let (best, bestLevel) = Loudness.loudestMoment(k)
            let n = min(win, k.count)
            let scene0 = stem.start + best
            var rest = Stereo(count: n)
            for i in 0..<n {
                rest.l[i] = kMix.l[scene0 + i] - k.l[best + i]
                rest.r[i] = kMix.r[scene0 + i] - k.r[best + i]
            }
            let refHere = stem.isReference ? nil : refK.map { Loudness.level($0, scene0..<(scene0 + n)) }
            let peakAt = Double(scene0) / Stereo.rate + Double(n) / Stereo.rate / 2
            let stemPeak = stem.audio.peak
            let heard =
                (0..<stem.audio.count).first { max(abs(stem.audio.l[$0]), abs(stem.audio.r[$0])) >= stemPeak * 0.05 }
                .map { Double(stem.start + $0) / Stereo.rate } ?? from0
            let near = (scene.markers ?? []).min { abs($0.t - heard) < abs($1.t - heard) }
            let marker = near.flatMap { m -> String? in
                let d = heard - m.t
                return abs(d) <= 0.5
                    ? "\(m.name) \(d >= 0 ? "+" : "−")\(Format.number(abs(d).rounded(places: 2)))s" : nil
            }
            func r1(_ v: Double) -> Double { v.rounded(places: 1) }
            let row = Row(
                id: stem.id, src: stem.ref.src, from: AudioAnalysis.round2(from0), to: AudioAnalysis.round2(to0),
                peakAt: AudioAnalysis.round2(peakAt), level: r1(bestLevel), rest: r1(Loudness.level(rest)),
                reference: refHere.flatMap { v in refLufs.map { v > $0 - 20 } == true ? r1(v) : nil },
                isReference: stem.isReference, marker: marker, speechOverlap: ov.seconds, overVoice: ov.overVoice,
                duck: stem.clip.duck, stemGain: stem.stemGain)
            rows.append(row)

            let name = stem.isReference ? "the scene audio" : "'\(stem.id)'"
            if stem.audio.peak >= 0.999 {
                let db = (20 * log10(Double(stem.audio.peak))).rounded(places: 1)
                warnings.append(
                    "\(name) clips on its own (peak \(Format.number(db)) dBFS after FX) — lower its gain; the master limiter cannot undo a clipped source"
                )
            }
            var competes = false
            if !stem.isReference {
                if bestLevel < -70 {
                    warnings.append(
                        "\(name) is practically silent (\(Format.number(row.level)) LUFS) — raise its level or remove it"
                    )
                } else if row.rest > -70, bestLevel < row.rest - 24 {
                    warnings.append(
                        "\(name) at \(Format.number(row.peakAt))s is buried: \(Format.number(r1(row.rest - bestLevel))) dB under what plays with it"
                    )
                }
                if let v = row.reference, let rl = refLufs, bestLevel > max(v, rl - 6) - 3 {
                    competes = true
                    warnings.append(
                        "\(name) at \(Format.number(row.peakAt))s competes with the scene audio: clip \(Format.number(row.level)) LUFS, scene audio \(Format.number(v)) there — check the intended foreground"
                    )
                } else if row.reference == nil, let rl = refLufs, bestLevel > rl + 6 {
                    competes = true
                    warnings.append(
                        "\(name) at \(Format.number(row.peakAt))s is \(Format.number(r1(bestLevel - rl))) dB louder than the scene audio's usual level — it will jump out"
                    )
                }
                if !competes, stem.clip.duck == 0, ov.seconds > 0.05, let d = ov.overVoice, d > -3 {
                    warnings.append(
                        "\(name) plays over speech for \(Format.number(ov.seconds))s and reaches \(Format.number(d)) dB vs the voice there — add duck 8–12 or lower it"
                    )
                } else if !competes, stem.clip.duck == 0, ov.seconds >= 2, to0 - from0 >= 8 {
                    warnings.append(
                        "\(name) plays \(Format.number(ov.seconds))s under speech with no duck — add duck 8–12 so the voice stays on top"
                    )
                }
            }
            func loud(_ x: ArraySlice<Float>) -> Bool { (x.map { abs($0) }.max() ?? 0) > 0.02 }
            if stem.clip.fadeIn <= 0, from0 > 0.001, loud(stem.audio.l.prefix(8)) || loud(stem.audio.r.prefix(8)) {
                warnings.append(
                    "\(name) starts mid-sound at \(Format.number(row.from))s with no fade (click) — add fadeIn 0.01–0.05"
                )
            }
            if stem.clip.fadeOut <= 0, loud(stem.audio.l.suffix(8)) || loud(stem.audio.r.suffix(8)) {
                warnings.append(
                    "\(name) is cut mid-sound at \(Format.number(row.to))s with no fade (click) — add fadeOut 0.02 or more"
                )
            }
        }
        let lufs = Loudness.integrated(kMix)
        if tp.db > -1 {
            warnings.insert(
                "the mix peaks at \(Format.number(tp.db.rounded(places: 1))) dBTP at \(Format.number(AudioAnalysis.round2(tp.at)))s (over −1): it will distort — lower the clips sounding there",
                at: 0)
        }
        return MixReport(
            listeningNote: SoundAudit.quietAccent(scene, rows: rows)
                ?? SoundAudit.timbreComparison(r.stems, from: from, to: to),
            duration: scene.duration, lufs: lufs.rounded(places: 1), truePeakDB: tp.db.rounded(places: 1),
            truePeakAt: AudioAnalysis.round2(tp.at), referenceLufs: refLufs.map { $0.rounded(places: 1) }, rows: rows,
            warnings: warnings, masteredLufs: masteredLufs, masteredTruePeakDB: masteredTP.db.rounded(places: 1),
            masterTarget: scene.loudness, masterLimited: limited, masterClippedSamples: clippedSamples)
    }

    public var text: String {
        var lines = [
            "mix: \(Format.number(lufs)) LUFS integrated, true peak \(Format.number(truePeakDB)) dBTP at \(Format.number(truePeakAt))s"
                + (referenceLufs.map { "; scene audio \(Format.number($0)) LUFS" } ?? "; no reference track")
        ]
        if let ml = masteredLufs, let mp = masteredTruePeakDB {
            lines.append(
                "mastered: \(Format.number(ml)) LUFS, true peak \(Format.number(mp)) dBTP"
                    + (masterTarget.map { " (target \(Format.number($0)))" } ?? " (no loudness target)")
                    + (masterLimited
                        ? "; limiter engaged (\(masterClippedSamples) samples over −1.5 dBFS before mastering)"
                        : "; no limiting needed"))
        }
        lines.append(
            "clips (post-FX; level = loudest 0.4s of the clip in LUFS; rest = everything else playing then; Δ = level − rest):"
        )
        for r in rows {
            var l =
                "  \(r.id)  \(Format.number(r.from))–\(Format.number(r.to))s  loudest at \(Format.number(r.peakAt))s  level \(Format.number(r.level))"
            if r.rest > -100 {
                l += "  rest \(Format.number(r.rest))  Δ \(Format.number((r.level - r.rest).rounded(places: 1)))"
            } else {
                l += "  alone"
            }
            if let v = r.reference { l += "  vs scene audio \(Format.number((r.level - v).rounded(places: 1)))" }
            if r.speechOverlap > 0 {
                l += "  over speech \(Format.number(r.speechOverlap))s"
                if let d = r.overVoice { l += " (worst \(Format.number(d)) dB vs voice)" }
                if r.duck > 0 { l += ", ducked \(Format.number(r.duck)) dB" }
            }
            if abs(r.stemGain - 1) > 1e-4 { l += "  stem \(AudioClip.dB(r.stemGain))" }
            if let m = r.marker { l += "  starts at \(m)" }
            lines.append(l)
        }
        if rows.isEmpty { lines.append("  (no sound in this range)") }
        lines.append(
            warnings.isEmpty
                ? "no problems measured" : "problems:\n" + warnings.map { "  ! " + $0 }.joined(separator: "\n"))
        if let listeningNote { lines.append("Listening check: " + listeningNote) }
        return lines.joined(separator: "\n")
    }
}
