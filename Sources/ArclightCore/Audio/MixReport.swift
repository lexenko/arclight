import Foundation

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
        let refK = r.stems.first(where: \.isReference).map { ref in
            var placed = Stereo(count: r.mix.count)
            placed.add(ref.audio, at: ref.start)
            return Loudness.kWeighted(placed)
        }
        let refLufs = refK.map { Loudness.integrated($0) }
        // Individually quiet layers can add up under narration. Compare the actual post-duck
        // sum against the reference in the same voiced windows, excluding pauses.
        if let refK, scene.audio?.role == "voice", r.stems.count > 2, !r.speech.isEmpty,
            let worst = SoundAudit.backgroundCompetition(mix: kMix, voice: refK, speech: r.speech, from: from, to: to)
        {
            warnings.append(
                "Combined background reaches \(Format.number(worst.delta)) LU vs narration near \(Format.number(worst.time))s. Check intelligibility there and thin competing layers."
            )
        }
        var rows: [Row] = []
        for stem in r.stems {
            let from0 = Double(stem.start) / Stereo.rate, to0 = Double(stem.range.upperBound) / Stereo.rate
            if let from, to0 < from { continue }
            if let to, from0 > to { continue }
            let analysis = StemAnalysis(
                stem: stem, mix: kMix, reference: refK, referenceLevel: refLufs,
                speech: r.speech, markers: scene.markers ?? [])
            rows.append(analysis.row)
            warnings += analysis.warnings()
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

    /// Keep full-precision measurements for warning thresholds. The row is
    /// rounded for display, including the existing rounded rest/reference gates.
    private struct StemAnalysis {
        let stem: SceneMix.Stem
        let row: Row
        let bestLevel: Double
        let stemPeak: Float
        let refLufs: Double?

        init(
            stem: SceneMix.Stem, mix kMix: Stereo, reference refK: Stereo?, referenceLevel refLufs: Double?,
            speech: [ClosedRange<Double>], markers: [Marker]
        ) {
            self.stem = stem
            self.refLufs = refLufs
            let from0 = Double(stem.start) / Stereo.rate, to0 = Double(stem.range.upperBound) / Stereo.rate
            let k = Loudness.kWeighted(stem.audio)
            let ov =
                stem.isReference
                ? SoundAudit.Overlap(seconds: 0, overVoice: nil)
                : SoundAudit.overlap(
                    start: stem.start, range: stem.range, k: k, speech: speech, voiceK: refK)
            let (best, bestLevel) = Loudness.loudestMoment(k)
            self.bestLevel = bestLevel
            let n = min(Int(0.4 * Stereo.rate), k.count)
            let scene0 = stem.start + best
            var rest = Stereo(count: n)
            for i in 0..<n {
                rest.l[i] = kMix.l[scene0 + i] - k.l[best + i]
                rest.r[i] = kMix.r[scene0 + i] - k.r[best + i]
            }
            let refHere = stem.isReference ? nil : refK.map { Loudness.level($0, scene0..<(scene0 + n)) }
            let peakAt = Double(scene0) / Stereo.rate + Double(n) / Stereo.rate / 2
            let stemPeak = stem.audio.peak
            self.stemPeak = stemPeak
            let heard =
                (0..<stem.audio.count).first { max(abs(stem.audio.l[$0]), abs(stem.audio.r[$0])) >= stemPeak * 0.05 }
                .map { Double(stem.start + $0) / Stereo.rate } ?? from0
            let near = markers.min { abs($0.t - heard) < abs($1.t - heard) }
            let marker = near.flatMap { m -> String? in
                let d = heard - m.t
                return abs(d) <= 0.5
                    ? "\(m.name) \(d >= 0 ? "+" : "−")\(Format.number(abs(d).rounded(places: 2)))s" : nil
            }
            func r1(_ v: Double) -> Double { v.rounded(places: 1) }
            row = Row(
                id: stem.id, src: stem.ref.src, from: AudioAnalysis.round2(from0), to: AudioAnalysis.round2(to0),
                peakAt: AudioAnalysis.round2(peakAt), level: r1(bestLevel), rest: r1(Loudness.level(rest)),
                reference: refHere.flatMap { v in refLufs.map { v > $0 - 20 } == true ? r1(v) : nil },
                isReference: stem.isReference, marker: marker, speechOverlap: ov.seconds, overVoice: ov.overVoice,
                duck: stem.clip.duck, stemGain: stem.stemGain)
        }

        func warnings() -> [String] {
            var warnings: [String] = []
            let from0 = Double(stem.start) / Stereo.rate, to0 = Double(stem.range.upperBound) / Stereo.rate
            let name = stem.isReference ? "the scene audio" : "'\(stem.id)'"
            if stemPeak >= 0.999 {
                let db = (20 * log10(Double(stemPeak))).rounded(places: 1)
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
                        "\(name) at \(Format.number(row.peakAt))s is buried: \(Format.number((row.rest - bestLevel).rounded(places: 1))) dB under what plays with it"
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
                        "\(name) at \(Format.number(row.peakAt))s is \(Format.number((bestLevel - rl).rounded(places: 1))) dB louder than the scene audio's usual level — it will jump out"
                    )
                }
                if !competes, stem.clip.duck == 0, row.speechOverlap > 0.05, let d = row.overVoice, d > -3 {
                    warnings.append(
                        "\(name) plays over speech for \(Format.number(row.speechOverlap))s and reaches \(Format.number(d)) dB vs the voice there — add duck 8–12 or lower it"
                    )
                } else if !competes, stem.clip.duck == 0, row.speechOverlap >= 2, to0 - from0 >= 8 {
                    warnings.append(
                        "\(name) plays \(Format.number(row.speechOverlap))s under speech with no duck — add duck 8–12 so the voice stays on top"
                    )
                }
            }
            func loud(_ x: ArraySlice<Float>) -> Bool { x.contains { abs($0) > 0.02 } }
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
            return warnings
        }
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
