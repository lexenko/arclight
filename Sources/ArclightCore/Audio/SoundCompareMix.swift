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

    /// Render a scene (or a bounded window on long scenes) into a limited Stereo slice for A/B comparison.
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

        // Warm the room for a full decay plus early reflections. Keep the limiter lookahead bounded.
        let decay = scene.room.flatMap { $0.effectiveMix > 0 ? $0.defaults.rt60Max : nil } ?? 0
        let ctxLo = max(0, clampedLo - (0.25 + decay))
        let ctxHi = min(scene.duration, clampedHi + 0.25)
        let ctxTotal = Int(((ctxHi - ctxLo) * Stereo.rate).rounded())
        guard ctxTotal > 0 else { return (Stereo(count: 0), true, []) }

        var mix = Stereo(count: ctxTotal)
        var sends = scene.room == nil ? nil : Stereo(count: ctxTotal)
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
            guard
                let stem = SceneMix.windowStem(
                    ref, clip: clip, url: url, from: ctxLo, to: ctxHi,
                    isRef: entry.isReference, gain: entry.stemGain)
            else { missing.append(ref.src); continue }
            let send = scene.room == nil ? 0 : Float(RoomBus.effectiveSend(for: ref, isReference: entry.isReference))
            for i in stem.audio.l.indices {
                let index = stem.start + i
                mix.l[index] += stem.audio.l[i]
                mix.r[index] += stem.audio.r[i]
                if send > 0 {
                    sends?.l[index] += stem.audio.l[i] * send
                    sends?.r[index] += stem.audio.r[i] * send
                }
            }
        }
        if let room = scene.room, let sends {
            let wet = RoomBus.renderReturn(sends, room: room)
            for i in 0..<ctxTotal {
                mix.l[i] += wet.l[i]
                mix.r[i] += wet.r[i]
            }
        }

        // A quiet passage cannot tell us the full scene's integrated loudness.
        // Preserve local dynamics and let the optional A/B match set monitor gain.
        let mastered = SceneMix.master(mix)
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
