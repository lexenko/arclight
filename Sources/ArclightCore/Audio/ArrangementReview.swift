import Accelerate
import Foundation

/// Suggest listening comparisons, never a grade. A unison, a short synthetic voice
/// or a prominent contact may be the whole point of a cue.
package struct ArrangementReview {
    package let observations: [String]
    package let start: Double
    package let duration: Double
    package let compareMusic: Bool
    package let doubleID: String?

    struct Event {
        let time: Double
        let pitch: Double
        let gate: Double?
    }

    struct Part {
        let name: String
        let voice: String
        let events: [Event]

        init?(_ stem: SceneMix.Stem, range: Range<Double>) {
            let ref = stem.ref
            guard !stem.isReference, let id = ref.id, !id.isEmpty, let phrase = ref.phrase,
                stem.stemGain > 0, stem.clip.gain > 0, phrase.texture == nil, phrase.hasValidTempo,
                (6...SoundPhrase.maximumNotes).contains(phrase.notes.count),
                ref.loop != true, ref.reverse != true, (ref.rate ?? 1) == 1, (ref.pitch ?? 0) == 0
            else { return nil }
            let unit = phrase.secondsPerUnit
            var selected = [Event]()
            for row in phrase.notes {
                guard (3...6).contains(row.count), row.allSatisfy(\.isFinite), row[0] >= 0 else { return nil }
                let time = stem.clip.offset + row[0] * unit - stem.clip.trim
                guard range.contains(time), time >= stem.clip.audibleStart, time < stem.clip.audibleEnd else {
                    continue
                }
                let i = Int((time * Stereo.rate).rounded()) - stem.start
                let stop = min(stem.audio.count, i + 5760)
                guard i >= 0, i < stop,
                    max(vDSP.maximumMagnitude(stem.audio.l[i..<stop]), vDSP.maximumMagnitude(stem.audio.r[i..<stop]))
                        > 0.001
                else { continue }
                let gate = row.count > 3 && row[3] > 0 ? row[3] * unit : nil
                selected.append(Event(time: time, pitch: row[1], gate: gate))
            }
            guard selected.count >= 6 else { return nil }
            name = id
            voice = phrase.voice ?? "sample"
            events = selected.sorted { $0.time < $1.time }
        }

        var label: String {
            String(name.prefix(52)).split(whereSeparator: \.isNewline).joined(separator: " ")
        }

        var singleLine: Bool {
            zip(events, events.dropFirst()).allSatisfy { $1.time - $0.time > 0.04 }
        }
    }

    struct Cue {
        let text: String
        let times: [Double]
        let id: String
    }

    /// Times are scene-relative, including trim. Use rendered stems for inclusion and
    /// signal checks. The persisted notes describe intent, not a transcription of the WAV.
    package static func inspect(_ rendered: SceneMix.Rendered, from: Double, to: Double) -> Self? {
        guard from >= 0, to <= 180, to - from >= 0.5, rendered.missing.isEmpty else { return nil }
        let music = rendered.stems.filter { $0.ref.role == "music" }
        guard !music.isEmpty else { return nil }
        let range = from..<to
        let parts = music.compactMap { stem -> Part? in
            guard stem.ref.phrase?.instrument.pitched == true else { return nil }
            return Part(stem, range: range)
        }
        let doubles = doublingCues(parts)
        let bows = shortBows(parts)
        let effects = brightHits(rendered.stems, music: music, range: range)
        let cues = [effects, bows].compactMap { $0 } + doubles
        guard !cues.isEmpty else { return nil }

        // Choose one playable passage with as many of the observations as possible.
        let length = min(6, to - from)
        let candidates = cues.flatMap(\.times).sorted()
        var best = 0, start = from, left = 0
        for i in candidates.indices {
            while candidates[i] - candidates[left] >= length - 0.25 { left += 1 }
            if i - left + 1 > best {
                best = i - left + 1
                start = min(to - length, max(from, candidates[left] - 0.125))
            }
        }
        let window = start..<(start + length)
        let doubleID = doubles.first { $0.times.contains(where: window.contains) }?.id
        return Self(
            observations: cues.map(\.text), start: start, duration: length,
            compareMusic: effects?.times.contains(where: window.contains) == true, doubleID: doubleID)
    }

    static func doublingCues(_ parts: [Part]) -> [Cue] {
        // Compare only single lines. A chord's interleaved pitches can accidentally
        // suggest a second melody. Bound comparisons on dense, multi-part scores.
        let lines = parts.filter(\.singleLine).prefix(48)
        var cues = [Cue]()
        for (i, a) in lines.enumerated() {
            for b in lines.dropFirst(i + 1) {
                let (shorter, longer) = a.events.count < b.events.count ? (a, b) : (b, a)
                var matched = [Int: [Event]]()
                var j = 0
                for note in shorter.events {
                    while j < longer.events.count, longer.events[j].time < note.time - 0.02 { j += 1 }
                    guard j < longer.events.count, abs(note.time - longer.events[j].time) <= 0.02 else { continue }
                    let delta = note.pitch - longer.events[j].pitch
                    for shift in [-24, -12, 0, 12, 24] where abs(delta - Double(shift)) < 0.05 {
                        matched[shift, default: []].append(note)
                    }
                }
                guard let pair = matched.max(by: { $0.value.count < $1.value.count }),
                    pair.value.count >= 8, pair.value.count * 5 >= shorter.events.count * 4,
                    Set(pair.value.map { $0.pitch.rounded() }).count >= 3,
                    let first = pair.value.first, let last = pair.value.last, last.time - first.time >= 2
                else { continue }
                let interval =
                    pair.key == 0 ? "in unison" : abs(pair.key) == 12 ? "an octave apart" : "two octaves apart"
                let text =
                    "\(shorter.label) and \(longer.label) start \(pair.value.count)/\(shorter.events.count) written notes of \(shorter.label) \(interval) within 20 ms (\(span(first.time, last.time)))."
                cues.append(Cue(text: text, times: pair.value.map(\.time), id: shorter.name))
            }
        }
        return Array(cues.sorted { $0.times.count > $1.times.count }.prefix(2))
    }

    static func shortBows(_ parts: [Part]) -> Cue? {
        var best: Cue?
        for part in parts where part.voice == "strings" {
            let short = part.events.filter { ($0.gate ?? .infinity) <= 0.18 }
            guard short.count >= 8, short.count * 4 >= part.events.count * 3,
                short.count > (best?.times.count ?? 0), let first = short.first, let last = short.last
            else { continue }
            let text =
                "In \(part.label), \(short.count) of \(part.events.count) synthesized string notes have gates of 180 ms or less (\(span(first.time, last.time))). Release tails can overlap. For short acoustic bows try spiccato on the same notes."
            best = Cue(text: text, times: short.map(\.time), id: part.name)
        }
        return best
    }

    static func span(_ from: Double, _ to: Double) -> String {
        String(format: "%.2f–%.2fs", from, to)
    }
}
