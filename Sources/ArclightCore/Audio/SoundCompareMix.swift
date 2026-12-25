import Foundation

/// Pure matched-loudness A/B gain calculation and bounded window rendering for Sound Studio comparison.
public enum SoundCompareMix {
    public enum MatchStatus: Equatable, Sendable {
        case matched(targetLUFS: Double, measuredA: Double, measuredB: Double)
        case shortRange(targetLUFS: Double, measuredA: Double, measuredB: Double)
        case unavailable(reason: String)

        public var isMatched: Bool {
            switch self {
            case .matched, .shortRange: return true
            case .unavailable: return false
            }
        }

        public var label: String {
            switch self {
            case .matched(let target, _, _):
                return "Matched · \(Format.number(target.rounded(places: 1))) LUFS"
            case .shortRange(let target, _, _):
                return "Short-range match · \(Format.number(target.rounded(places: 1))) LUFS"
            case .unavailable(let reason):
                return "Match unavailable · \(reason)"
            }
        }
    }

    public struct MatchResult: Equatable, Sendable {
        public var gainA: Double
        public var gainB: Double
        public var status: MatchStatus
        public var truePeakADB: Double
        public var truePeakBDB: Double

        public init(
            gainA: Double, gainB: Double, status: MatchStatus, truePeakADB: Double, truePeakBDB: Double
        ) {
            self.gainA = gainA
            self.gainB = gainB
            self.status = status
            self.truePeakADB = truePeakADB
            self.truePeakBDB = truePeakBDB
        }
    }

    public static let minIntegratedDuration = 0.4
    public static let ceilingDBTP = -1.0
    public static let silenceFloorLUFS = -70.0

    /// Calculate matched-loudness linear monitor gains for two stereo buffers over the same window.
    /// Targets the lower of measured A/B loudness, then attenuates both sides equally if needed
    /// so neither exceeds the `-1.0 dBTP` true-peak ceiling.
    public static func matchGains(a: Stereo, b: Stereo) -> MatchResult {
        guard a.count > 0, b.count > 0 else {
            return MatchResult(
                gainA: 1, gainB: 1, status: .unavailable(reason: "empty audio"),
                truePeakADB: -120, truePeakBDB: -120)
        }
        let duration = Double(min(a.count, b.count)) / Stereo.rate
        let kA = Loudness.kWeighted(a)
        let kB = Loudness.kWeighted(b)

        let isShortRange = duration < minIntegratedDuration
        let lufsA = isShortRange ? Loudness.level(kA) : Loudness.integrated(kA)
        let lufsB = isShortRange ? Loudness.level(kB) : Loudness.integrated(kB)

        let rawPeakA = Loudness.truePeak(a).db
        let rawPeakB = Loudness.truePeak(b).db

        guard lufsA.isFinite, lufsB.isFinite, lufsA > silenceFloorLUFS, lufsB > silenceFloorLUFS else {
            let reason =
                (lufsA <= silenceFloorLUFS && lufsB <= silenceFloorLUFS)
                ? "silence" : "one side is silent"
            return MatchResult(
                gainA: 1, gainB: 1, status: .unavailable(reason: reason),
                truePeakADB: rawPeakA, truePeakBDB: rawPeakB)
        }

        // Target the quieter of the two sides so we primarily attenuate instead of boosting noise/peaks.
        let target = min(lufsA, lufsB)
        var gainADB = target - lufsA
        var gainBDB = target - lufsB

        // Enforce -1.0 dBTP ceiling by attenuating BOTH sides identically if either would exceed it.
        let projectedPeakA = rawPeakA + gainADB
        let projectedPeakB = rawPeakB + gainBDB
        let overshoot = max(projectedPeakA - ceilingDBTP, projectedPeakB - ceilingDBTP, 0)
        if overshoot > 0 {
            gainADB -= overshoot
            gainBDB -= overshoot
        }

        let linearA = pow(10.0, gainADB / 20.0)
        let linearB = pow(10.0, gainBDB / 20.0)
        let finalTarget = target - overshoot

        let status: MatchStatus =
            isShortRange
            ? .shortRange(targetLUFS: finalTarget, measuredA: lufsA, measuredB: lufsB)
            : .matched(targetLUFS: finalTarget, measuredA: lufsA, measuredB: lufsB)

        return MatchResult(
            gainA: linearA, gainB: linearB, status: status,
            truePeakADB: rawPeakA + gainADB, truePeakBDB: rawPeakB + gainBDB)
    }

    /// Render a scene (or a bounded window on long scenes) into a mastered Stereo slice for A/B comparison.
    public static func renderWindow(
        _ scene: Scene,
        assets: URL?,
        range: ClosedRange<Double>
    ) -> (audio: Stereo, isWindowPreview: Bool, missing: [String]) {
        let clampedLo = max(0, min(scene.duration, range.lowerBound))
        let clampedHi = max(clampedLo, min(scene.duration, range.upperBound))
        guard clampedHi > clampedLo else { return (Stereo(count: 0), false, []) }

        if scene.duration <= 180 {
            let rendered = SceneMix.render(scene, assets: assets, retainStems: false)
            let mastered = SceneMix.master(rendered.mix, loudness: scene.loudness)
            let startIdx = max(0, min(mastered.count, Int((clampedLo * Stereo.rate).rounded())))
            let endIdx = max(startIdx, min(mastered.count, Int((clampedHi * Stereo.rate).rounded())))
            let slice = Stereo(l: Array(mastered.l[startIdx..<endIdx]), r: Array(mastered.r[startIdx..<endIdx]))
            return (slice, false, rendered.missing)
        }

        // Long-scene bounded window render with 0.25s pre/post context for limiter/filters.
        let pad = 0.25
        let ctxLo = max(0, clampedLo - pad)
        let ctxHi = min(scene.duration, clampedHi + pad)
        let ctxTotal = Int(((ctxHi - ctxLo) * Stereo.rate).rounded())
        guard ctxTotal > 0 else { return (Stereo(count: 0), true, []) }

        var mix = Stereo(count: ctxTotal)
        var files: [URL: Stereo] = [:]
        var missing: [String] = []
        let speech = SoundAudit.speechPhrases(scene, assets: assets)

        for entry in scene.resolvedAudibleClips() {
            let ref = entry.ref
            let url = SceneAudio.url(ref, assets: assets)
            guard let info = SceneAudio.info(url) else { missing.append(ref.src); continue }
            let clip = AudioClip(
                ref, fileDuration: info.duration, sceneDuration: scene.duration,
                speech: entry.isReference ? [] : speech)
            guard clip.audibleEnd > ctxLo, clip.audibleStart < ctxHi else { continue }
            if files[url] == nil { files[url] = try? Stereo.read(url) }
            guard let file = files[url], file.count > 0 else { missing.append(ref.src); continue }

            let pan = clip.panGains
            let stemG = Float(entry.stemGain)
            let a = max(Int((ctxLo * Stereo.rate).rounded()), Int((clip.audibleStart * Stereo.rate).rounded()))
            let b = min(Int((ctxHi * Stereo.rate).rounded()), Int((clip.audibleEnd * Stereo.rate).rounded()))
            guard b > a else { continue }
            let baseIdx = Int((ctxLo * Stereo.rate).rounded())
            if clip.isLooped {
                let trimSamples = max(0, min(file.count, Int((clip.trim * Stereo.rate).rounded())))
                guard file.count > trimSamples else { continue }
                let fadeSamples = Int((clip.effectiveLoopFade * Stereo.rate).rounded())
                for sIdx in a..<b {
                    let t = Double(sIdx) / Stereo.rate
                    let k = max(0, Int(((t - clip.offset) * Stereo.rate).rounded()))
                    let outIdx = sIdx - baseIdx
                    guard outIdx >= 0, outIdx < ctxTotal else { continue }
                    let s = AudioClip.sampleLooped(
                        file, trimSamples: trimSamples, sampleIndex: k, fadeSamples: fadeSamples)
                    let g = Float(clip.envelope(at: t)) * stemG
                    mix.l[outIdx] += s.l * g * Float(pan.l)
                    mix.r[outIdx] += s.r * g * Float(pan.r)
                }
            } else {
                for sIdx in a..<b {
                    let t = Double(sIdx) / Stereo.rate
                    let j = Int((clip.filePosition(at: t) * Stereo.rate).rounded())
                    guard j >= 0, j < file.count else { continue }
                    let outIdx = sIdx - baseIdx
                    guard outIdx >= 0, outIdx < ctxTotal else { continue }
                    let g = Float(clip.envelope(at: t)) * stemG
                    mix.l[outIdx] += file.l[j] * g * Float(pan.l)
                    mix.r[outIdx] += file.r[j] * g * Float(pan.r)
                }
            }
        }

        let mastered = SceneMix.master(mix, loudness: scene.loudness)
        let trimStart = max(0, min(mastered.count, Int(((clampedLo - ctxLo) * Stereo.rate).rounded())))
        let trimCount = max(0, min(mastered.count - trimStart, Int(((clampedHi - clampedLo) * Stereo.rate).rounded())))
        let slice = Stereo(
            l: Array(mastered.l[trimStart..<(trimStart + trimCount)]),
            r: Array(mastered.r[trimStart..<(trimStart + trimCount)]))
        return (slice, true, missing)
    }

    /// Return a scaled copy of `stereo` for verification/playback.
    public static func scaled(_ stereo: Stereo, by gain: Double) -> Stereo {
        let g = Float(gain)
        return Stereo(l: stereo.l.map { $0 * g }, r: stereo.r.map { $0 * g })
    }
}
