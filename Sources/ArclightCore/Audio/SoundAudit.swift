import Foundation

public enum SoundAudit {
    private static let phraseCache = AudioAnalysisCache<[ClosedRange<Double>]>()

    public static func speechPhrases(_ scene: Scene, assets: URL?) -> [ClosedRange<Double>] {
        guard let ref = speechReference(in: scene) else { return [] }
        let url = SceneAudio.url(ref, assets: assets)
        guard let info = SceneAudio.info(url) else { return [] }
        let clip = AudioClip(ref, fileDuration: info.duration, sceneDuration: scene.duration)
        return speechPhrases(in: clip, source: sourcePhrases(url))
    }

    package static func speechReference(in scene: Scene) -> AudioRef? {
        guard let ref = scene.audio, ref.role == nil || ref.role == "voice", ref.mute != true, !ref.src.isEmpty,
            !scene.isStemMuted(for: ref, isReference: true)
        else { return nil }
        return ref
    }

    package static func sourcePhrases(_ url: URL) -> [ClosedRange<Double>] {
        phraseCache.value(for: url) { try? AudioAnalysis.analyze(url).phrases } ?? []
    }

    /// Analysis belongs to the source. Projection depends on the current edit,
    /// including the clip length and both trim boundaries.
    package static func speechPhrases(
        in clip: AudioClip, source phrases: [ClosedRange<Double>]
    ) -> [ClosedRange<Double>] {
        let shift = clip.offset - clip.trim
        return phrases.compactMap { p in
            let lo = max(clip.audibleStart, p.lowerBound + shift)
            let hi = min(clip.audibleEnd, p.upperBound + shift)
            return hi > lo ? lo...hi : nil
        }
    }

    public struct Overlap: Equatable, Sendable {
        public var seconds: Double
        public var overVoice: Double?
    }

    public static func overlap(
        start: Int, range: Range<Int>, k: Stereo, speech: [ClosedRange<Double>], voiceK: Stereo?
    ) -> Overlap {
        guard let voiceK, !speech.isEmpty else { return Overlap(seconds: 0, overVoice: nil) }
        var seconds = 0.0, worst: Double?
        for p in speech {
            let lo = max(start, Int((p.lowerBound * Stereo.rate).rounded()))
            let hi = min(range.upperBound, Int((p.upperBound * Stereo.rate).rounded()))
            guard hi > lo else { continue }
            seconds += Double(hi - lo) / Stereo.rate
            let d = Loudness.level(k, (lo - start)..<(hi - start)) - Loudness.level(voiceK, lo..<hi)
            worst = max(worst ?? -.infinity, d)
        }
        return Overlap(seconds: seconds.rounded(places: 2), overVoice: worst.map { $0.rounded(places: 1) })
    }

    static func backgroundCompetition(
        mix: Stereo, voice: Stereo, speech: [ClosedRange<Double>],
        from: Double?, to: Double?
    ) -> (delta: Double, time: Double)? {
        let window = Int(0.4 * Stereo.rate)
        let threshold = max(-60, Loudness.integrated(voice) - 12)
        var result: (delta: Double, time: Double)?
        for phrase in speech {
            let start = max(phrase.lowerBound, from ?? 0)
            let end = min(phrase.upperBound, to ?? mix.duration)
            guard end - start >= 0.4 else { continue }
            var i = Int((start * Stereo.rate).rounded())
            let stop = min(mix.count, voice.count, Int((end * Stereo.rate).rounded()))
            while i + window <= stop {
                let range = i..<(i + window)
                let spoken = Loudness.level(voice, range)
                if spoken >= threshold {
                    var energy = 0.0
                    for j in range {
                        let l = Double(mix.l[j] - voice.l[j])
                        let r = Double(mix.r[j] - voice.r[j])
                        energy += l * l + r * r
                    }
                    let difference = Loudness.lufs(energy / Double(window)) - spoken
                    if difference > (result?.delta ?? -6) {
                        result = (
                            difference.rounded(places: 1), (Double(i + window / 2) / Stereo.rate).rounded(places: 2)
                        )
                    }
                }
                i += window / 2
            }
        }
        return result
    }

    public static let endingWindow = 0.35, endingMaxLength = 4.0, extremePitch = 12.0

    public static func crossScene(_ scenes: [Scene], assets: URL?) -> [String] {
        struct Use {
            var scene: String
            var at: Double
            var ending: Bool
        }
        var uses: [String: [Use]] = [:]
        var out: [String] = []
        for sc in scenes {
            for ref in sc.arrangedSounds where ref.mute != true && !ref.src.isEmpty {
                let id = ref.id ?? ref.src
                if let p = ref.pitch, abs(p) >= extremePitch {
                    out.append(
                        "'\(id)' in \(sc.id) is pitched \(p > 0 ? "+" : "−")\(Format.number(abs(p))) semitones — over an octave usually sounds unnatural; keep within ±12 unless deliberate"
                    )
                }
                if let r = ref.rate, r < 0.5 || r > 2 {
                    out.append(
                        "'\(id)' in \(sc.id) plays at rate \(Format.number(r)) — far from natural speed; check it is deliberate"
                    )
                }
                guard let d = SceneAudio.info(SceneAudio.url(ref, assets: assets))?.duration else { continue }
                let clip = AudioClip(ref, fileDuration: d, sceneDuration: sc.duration)
                guard clip.audibleEnd > clip.audibleStart, ref.role == nil || ref.role == "sfx" else { continue }
                let ending =
                    clip.audibleEnd - clip.audibleStart <= endingMaxLength
                    && clip.audibleEnd >= sc.duration - endingWindow
                uses[ref.src, default: []].append(Use(scene: sc.id, at: clip.audibleStart, ending: ending))
            }
        }
        for (src, list) in uses.sorted(by: { $0.key < $1.key }) {
            var seen = Set<String>()
            let endings = list.filter { $0.ending && seen.insert($0.scene).inserted }
            seen.removeAll()
            let distinct = list.filter { seen.insert($0.scene).inserted }
            if endings.count >= 2 {
                out.append(
                    "'\(src)' ends \(endings.count) scenes (\(endings.map(\.scene).joined(separator: ", "))) — the same sting at every cut feels repetitive; vary it or let one music bed carry across"
                )
            } else if distinct.count >= 2 {
                let shown = distinct.prefix(6).map { "\($0.scene)@\(Format.number($0.at.rounded(places: 1)))s" }
                out.append(
                    "'\(src)' repeats in \(distinct.count) scenes (\(shown.joined(separator: ", "))\(distinct.count > 6 ? ", …" : "")) — check whether the repetition is a motif or an accidental copy"
                )
            }
        }
        return out
    }

    // Find a listening candidate, not a defect. A short accent can be intentional even
    // well below speech. Use the simultaneous voice here, never its whole-scene average.
    static func quietAccent(_ scene: Scene, rows: [MixReport.Row]) -> String? {
        guard scene.audio?.role == "voice" else { return nil }
        let candidates = rows.compactMap { row -> (MixReport.Row, Double)? in
            guard !row.isReference, row.to - row.from <= 1, row.speechOverlap > 0,
                let voice = row.reference, row.level < voice - 10,
                let sound = scene.sound(row.id), sound.role == nil || sound.role == "sfx"
            else { return nil }
            return (row, voice - row.level)
        }
        guard let (row, gap) = candidates.max(by: { $0.1 < $1.1 }) else { return nil }
        return
            "'\(row.id)' near \(Format.number(row.peakAt))s sits \(Format.number(gap.rounded(places: 1))) dB below the voice. If it carries the action, check that it survives speech. Compare timing or timbre before raising gain."
    }

    /// Offer one audible comparison for the selected passage. A written onset, clip count
    /// or pitch setting is evidence for where to listen, never a verdict on the recording.
    static func timbreComparison(_ stems: [SceneMix.Stem], from: Double?, to: Double?) -> String? {
        let start = from ?? 0, end = to ?? .infinity
        var accents: [Double] = []
        for stem in stems where !stem.isReference && stem.stemGain > 0 && stem.clip.gain > 0 {
            let clip = stem.clip, ref = stem.ref
            let lo = max(start, clip.audibleStart), hi = min(end, clip.audibleEnd)
            guard lo < hi else { continue }
            if let part = ref.phrase, let voice = part.voice,
                ref.loop != true, ref.reverse != true, (ref.rate ?? 1) == 1
            {
                if voice == "bounce" {
                    let attacks = part.scheduledStarts(in: clip, from: lo, to: hi, limit: SoundPhrase.maximumNotes)
                    if clustered(Set(attacks).sorted()) {
                        return
                            "'\(stem.id)' repeats a small ball impact in quick succession. Listen for a mechanical rattle. Try keeping only the first bounce and the last settle."
                    }
                } else if ref.role == "music", part.instrument.pitched, part.dynamics == nil,
                    evenPulse(part, in: clip, from: lo, to: hi)
                {
                    return
                        "'\(stem.id)' has evenly spaced \(voice) attacks at the same written level. Keep that pulse if it carries the scene. Otherwise compare a rest or a change of emphasis."
                }
            }
            guard ref.role == nil || ref.role == "sfx" else { continue }
            if let pitch = ref.pitch, abs(pitch) >= 4, clip.audibleEnd - clip.audibleStart < 2 {
                return
                    "'\(stem.id)' shifts \(Format.number(pitch)) semitones. If the object should keep its identity, compare at pitch 0. "
                    + SoundLibrary.contactHint
            }
            if ref.phrase == nil, clip.audibleStart >= start, clip.audibleEnd - clip.audibleStart < 0.5 {
                accents.append(clip.audibleStart)
            }
        }
        if clustered(accents.sorted()) {
            return "Several short effects land close together. Listen once with only the decisive contacts. "
                + SoundLibrary.contactHint
        }
        return nil
    }

    private static func clustered(_ times: [Double]) -> Bool {
        times.indices.dropFirst(5).contains { times[$0] - times[$0 - 5] <= 3 }
    }

    // Count a chord once. Swing, accents and deliberate dynamics already give
    // the phrase shape, regardless of which instrument plays it.
    private static func evenPulse(_ part: SoundPhrase, in clip: AudioClip, from: Double, to: Double) -> Bool {
        let attacks: [(time: Double, peak: Double)] = part.scheduledAttacks(
            in: clip, from: from, to: to, limit: SoundPhrase.maximumNotes
        ) { time, row in row.count >= 3 ? (time, row[2]) : nil }
        let peaks = Dictionary(attacks, uniquingKeysWith: max)
        let times = peaks.keys.sorted()
        return times.indices.dropFirst(5).contains { end in
            let start = end - 5
            let step = (times[end] - times[start]) / 5
            guard (0.06...0.6).contains(step) else { return false }
            return (1...5).allSatisfy { i in
                abs(times[start + i] - times[start] - Double(i) * step) < 0.01
                    && peaks[times[start + i]] == peaks[times[start]]
            }
        }
    }

    public static func cueNotes(_ scene: Scene, report: MixReport) -> [String] {
        let listening = [report.listeningNote].compactMap { $0 }
        guard !(scene.markers ?? []).isEmpty else { return listening }
        return listening
            + report.rows.filter { row in
                let role = scene.sound(row.id)?.role
                return !row.isReference && row.marker == nil && (role == nil || role == "sfx")
            }.map {
                "'\($0.id)' at \(Format.number($0.from))s has no event marker within 0.5s — check the cue matches something on screen"
            }
    }

    public static func suggestions(
        _ m: AudioDescriptors, fields: [String: JSONValue], refLufs: Double?, isMusic: Bool
    ) -> [String] {
        var out: [String] = []
        func unset(_ k: String) -> Bool { fields[k] == nil || fields[k] == .null }
        if m.lead > 0.05, unset("trim") {
            out.append(
                "trim \(Format.number(m.lead)) or place it that much earlier — the sound starts \(Format.number(m.lead))s into the file"
            )
        }
        if m.abruptStart, unset("fadeIn") { out.append("fadeIn 0.01–0.02 (it starts mid-wave)") }
        if m.abruptEnd, unset("fadeOut") { out.append("fadeOut 0.02 or more (it ends mid-wave)") }
        if m.clipped {
            out.append("the file itself is clipped — gain cannot fix it; regenerate or pick another source")
        }
        if let ref = refLufs {
            if unset("gain"), unset("level"), !isMusic {
                let g = min(4, max(0, pow(10, (ref - 10 - m.momentaryMax) / 20)))
                out.append("level:-10 sits 10 dB under the voice (gain \(Format.number(g.rounded(places: 3))))")
            }
            if isMusic, unset("duck") { out.append("duck 8–12 so the voice stays on top of the music") }
            if !isMusic, m.bands.count > 3, m.bands[3] > 0.3, unset("lowpass") {
                out.append("a lot of 2–5 kHz (harsh under a voice) — try lowpass 7000–9000")
            }
        }
        if (m.bands.first ?? 0) > 0.3 {
            out.append("sub-heavy — most of it vanishes on phone speakers; layer a mid-range click if it must read")
        }
        return out
    }
}
