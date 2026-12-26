import ArclightCore
import Foundation

/// A view of the stored performance, in scene seconds. The source order is retained
/// even for chords and unsorted phrases. Selection addresses a row, never a timestamp.
struct PhraseTimeline {
    struct Event: Identifiable, Equatable, Sendable {
        let id: Int
        var time: Double
        var pitch: Double
        var db: Double
        var gate: Double?
        var pan: Double
    }

    let phrase: SoundPhrase
    let instrument: SoundPhrase.Instrument
    let events: [Event]
    let origin: Double
    let secondsPerUnit: Double
    let bounds: ClosedRange<Double>
    let rate: Double
    private let fx: ClipFX?
    private let muted: Bool

    init?(ref: AudioRef, duration: Double) {
        guard let phrase = ref.phrase, phrase.texture == nil,
            (1...SoundPhrase.maximumNotes).contains(phrase.notes.count),
            ref.loop != true, ref.reverse != true,
            phrase.bpm.map({ (25...320).contains($0) }) ?? true
        else { return nil }
        let fx = ClipFX(ref)
        self.fx = fx
        muted = ref.mute == true || (ref.gain ?? 1) == 0
        let rate = fx?.rate ?? 1
        let offset = ref.offset ?? 0
        let origin = offset - max(0, ref.trim ?? 0)
        let unit = (phrase.bpm.map { 60 / $0 } ?? 1) / rate
        let lo = max(0, offset)
        let hi = min(duration, origin + 60 / rate, offset + (ref.length ?? .infinity))
        guard lo.isFinite, hi.isFinite, hi > lo, origin.isFinite else { return nil }
        let instrument = phrase.instrument
        var events = [Event]()
        for (id, row) in phrase.notes.enumerated() {
            guard (3...6).contains(row.count), row.allSatisfy(\.isFinite),
                row[0] >= 0, row[0] * unit * rate < 60, instrument.pitchRange.contains(row[1]),
                (-60 ... -1).contains(row[2]), row.count < 4 || (0...60).contains(row[3]),
                row.count < 5 || (-1...1).contains(row[4]),
                row.count < 6 || (0...30).contains(row[5])
            else { return nil }
            events.append(
                Event(
                    id: id, time: origin + row[0] * unit, pitch: row[1], db: row[2],
                    gate: row.count > 3 && row[3] > 0 ? row[3] * unit : nil, pan: row.count > 4 ? row[4] : 0))
        }
        self.phrase = phrase
        self.instrument = instrument
        self.events = events
        self.origin = origin
        self.rate = rate
        secondsPerUnit = unit
        bounds = lo...hi
    }

    var ordered: [Event] { events.sorted { ($0.time, $0.pitch, $0.id) < ($1.time, $1.pitch, $1.id) } }

    func contains(_ time: Double) -> Bool { time >= bounds.lowerBound && time < bounds.upperBound }

    var visible: [Event] { ordered.filter { contains($0.time) } }

    var countLabel: String {
        let n = visible.count
        return "\(n) " + (instrument.pitched ? (n == 1 ? "note" : "notes") : (n == 1 ? "hit" : "hits"))
    }

    func name(for pitch: Double) -> String {
        if !instrument.pitched { return String(format: "%+.2g st", pitch) }
        let key = Int(pitch.rounded())
        let names = ["C", "C♯", "D", "D♯", "E", "F", "F♯", "G", "G♯", "A", "A♯", "B"]
        let cents = Int(((pitch - Double(key)) * 100).rounded())
        return names[(key % 12 + 12) % 12] + "\(Int(floor(Double(key) / 12)) - 1)"
            + (cents == 0 ? "" : String(format: "%+d¢", cents))
    }

    /// Untimed one-shots get a contact marker. They do not acquire an explicit gate
    /// until the user deliberately trims one.
    func duration(of event: Event) -> Double? {
        event.gate ?? instrument.defaultGate.map { $0 / rate }
    }

    func levelWarning(at e: Event) -> String? {
        if muted { return "Clip muted or at zero level" }
        if let fx, fx.automationGain(at: e.time - origin) <= 0.0001 {
            return "Automation is at zero here"
        }
        return nil
    }

    func nearest(to t: Double) -> Event? {
        let available = visible
        let active = available.filter { levelWarning(at: $0) == nil }
        return (active.isEmpty ? available : active).min { abs($0.time - t) < abs($1.time - t) }
    }

    enum Change {
        case update(Event)
        case duplicate(Int)
        case insert(like: Int, time: Double, pitch: Double)
        case voice(String)
        case delete(Int)
    }

    /// Return nil for the phrase only when its last event was explicitly removed.
    func applying(_ change: Change) throws -> (phrase: SoundPhrase?, selection: Int?) {
        var rows = phrase.notes
        let selection: Int
        let invalid = ModelError.invalid("This event changed. Select it again.")
        switch change {
        case .update(let e):
            guard events.indices.contains(e.id) else { throw invalid }
            let old = events[e.id]
            guard contains(e.time), instrument.pitchRange.contains(e.pitch),
                (-60 ... -1).contains(e.db), (-1...1).contains(e.pan),
                e.gate.map({ $0.isFinite && $0 > 0 && $0 / secondsPerUnit <= 60 }) ?? true
            else { throw ModelError.invalid("Keep the event inside the clip and within the instrument’s range.") }
            // Preserve optional fields, including the original attack and any exact beat values.
            var row = rows[e.id]
            if old.time != e.time { row[0] = max(0, (e.time - origin) / secondsPerUnit) }
            row[1] = e.pitch
            row[2] = e.db
            if old.gate != e.gate {
                if row.count < 4 { row.append(0) }
                row[3] = (e.gate ?? 0) / secondsPerUnit
            }
            if old.pan != e.pan {
                while row.count < 5 { row.append(0) }
                row[4] = e.pan
            }
            rows[e.id] = row
            selection = e.id

        case .voice(let name):
            guard phrase.supportsVoice(name) else {
                throw ModelError.invalid("Choose an instrument that can play this part’s full pitch range.")
            }
            return (phrase.revoiced(name), nil)
        case .duplicate(let i):
            guard events.indices.contains(i), contains(events[i].time) else { throw invalid }
            let e = events[i]
            let step = max(0.05, min(e.gate ?? secondsPerUnit / 2, 1))
            // Prefer the next gap. An exact unison would hide the duplicate underneath
            // an existing event and double its level without a visible explanation.
            let occupied = events.filter { abs($0.pitch - e.pitch) < 0.01 }.map(\.time)
            let candidates = [1.0, 0.5, 1.5, 2, 0.25, 0.75, -1, -0.5, -1.5, -2, -0.25, -0.75]
            guard
                let time = candidates.map({ e.time + $0 * step }).first(where: { t in
                    contains(t) && t < bounds.upperBound - 0.011 && !occupied.contains { abs($0 - t) < 0.01 }
                })
            else { throw ModelError.invalid("Make room for a copy inside this clip.") }
            return try applying(.insert(like: i, time: time, pitch: e.pitch))

        case .insert(let i, let time, let pitch):
            guard events.indices.contains(i), contains(time), instrument.pitchRange.contains(pitch) else {
                throw invalid
            }
            guard rows.count < SoundPhrase.maximumNotes else {
                throw ModelError.invalid("This part already has \(SoundPhrase.maximumNotes) events.")
            }
            guard !events.contains(where: { abs($0.time - time) < 0.001 && abs($0.pitch - pitch) < 0.01 }) else {
                throw ModelError.invalid("An event is already here.")
            }
            var row = rows[i]
            row[0] = (time - origin) / secondsPerUnit
            row[1] = pitch
            selection = rows.count
            rows.append(row)

        case .delete(let i):
            guard events.indices.contains(i), contains(events[i].time) else { throw invalid }
            rows.remove(at: i)
            if rows.isEmpty { return (nil, nil) }
            let next = visible.filter { $0.id != i }.min {
                abs($0.time - events[i].time) < abs($1.time - events[i].time)
            }
            return (phrase.replacingNotes(rows), next.map { $0.id > i ? $0.id - 1 : $0.id })
        }
        return (phrase.replacingNotes(rows), selection)
    }
}

extension SoundClipPlacement {
    var performance: PhraseTimeline? {
        guard !isReference, key.selectionId != nil, !isMissingMedia else { return nil }
        return PhraseTimeline(ref: ref, duration: clip.sceneDuration)
    }
}
