import Foundation

extension SoundPhrase {
    /// A validated note in seconds and sample frames. The persisted array stays
    /// unchanged, including optional columns and the source order of simultaneous hits.
    struct Note {
        let index: Int
        let time: Double
        let beat: Int
        let pitch: Double
        let peakDB: Double
        let gate: Double?
        let gateSamples: Int?
        let pan: Double
        let attack: Double?
        let effort: Double
        let seed: UInt64
        var glideFrom: Double?
        var glideSeconds: Double = 0

        var missedClip: ModelError { .invalid("Note \(index + 1) misses the clip.") }
    }

    /// Validate the whole part before loading or synthesizing a single note.
    func prepareNotes(unit: Double, available: Double, voice: BuiltInVoice?, takes: [Take]) throws -> [Note] {
        let baseSeed = UInt64(bitPattern: Int64(seed ?? 0))
        var occurrences: [UInt64: Int] = [:]
        var events: [Note] = []
        events.reserveCapacity(notes.count)
        for (index, row) in notes.enumerated() {
            guard (3...6).contains(row.count), row.allSatisfy({ $0.isFinite }), row[0] >= 0,
                row[0] * unit < available, (-60 ... -1).contains(row[2]),
                row.count < 4 || (0...60).contains(row[3]), row.count < 5 || (-1...1).contains(row[4]),
                row.count < 6 || (0...30).contains(row[5])
            else {
                throw ModelError.invalid(
                    "Note \(index+1) needs [time, pitch, peak dBFS −60…−1, optional gate, optional pan ±1, optional attack] inside the scene and first 60s of the part."
                )
            }
            try validatePitch(row[1], number: index + 1, voice: voice, takes: takes)
            let time = row[0] * unit
            let beat = Int((time * Stereo.rate).rounded())
            let gate = row.count > 3 && row[3] > 0 ? row[3] * unit : nil
            let gateSamples = gate.map { Int(($0 * Stereo.rate).rounded()) }
            // An unrelated insertion must not reseed later notes. Only identical
            // events share an occurrence counter.
            var hash = PerformanceHash()
            hash.mixBytes(self.voice ?? "sample")
            hash.mix(beat)
            hash.mix(Int((row[1] * 1000).rounded()))
            hash.mix(gateSamples ?? 0)
            let ordinal = occurrences[hash.value, default: 0]
            occurrences[hash.value] = ordinal + 1
            events.append(
                Note(
                    index: index, time: time, beat: beat, pitch: row[1], peakDB: row[2], gate: gate,
                    gateSamples: gateSamples, pan: row.count > 4 ? row[4] : 0,
                    attack: row.count > 5 && row[5] > 0 ? row[5] * unit : nil,
                    effort: effort ?? Self.effort(forPeakDB: row[2]),
                    seed: Self.eventSeed(hash.value ^ baseSeed, ordinal: ordinal)))
        }
        if let duration = voice?.instrument.defaultGate {
            applyGlides(to: &events, defaultDuration: duration)
        }
        return events
    }

    private func validatePitch(_ pitch: Double, number: Int, voice: BuiltInVoice?, takes: [Take]) throws {
        guard let voice else {
            guard takes.contains(where: { abs($0.pitch - pitch) <= 24 }) else {
                throw pitchError(pitch, note: number, sources: takes)
            }
            return
        }
        let range = voice.instrument.pitchRange
        guard !range.contains(pitch) else { return }
        let bounds = "\(Int(range.lowerBound))…\(Int(range.upperBound))"
        switch voice {
        case .synth(let synth):
            throw ModelError.invalid("Pitch \(pitch) outside \(synth.rawValue) range \(bounds) at note \(number).")
        case .played(let instrument):
            throw ModelError.invalid("\(instrument.rawValue) needs MIDI \(bounds) at note \(number).")
        case .contact(let contact):
            throw ModelError.invalid(
                "\(contact.rawValue) note \(number) uses ±1 semitone of body tuning. Use 0 and vary peak dBFS for the force of the strike."
            )
        }
    }

    /// Find the preceding connected pitch without reordering the audio mix.
    private func applyGlides(to events: inout [Note], defaultDuration: Double) {
        let ms = glideMs ?? (legato == true ? 55 : 0)
        guard ms > 0 else { return }
        let order = events.indices.sorted { (notes[$0][0], $0) < (notes[$1][0], $1) }
        for (position, index) in order.enumerated() {
            let event = events[index]
            guard
                let previous = order[..<position].reversed().first(where: {
                    abs(events[$0].time - event.time) >= 1e-6 && abs(events[$0].pitch - event.pitch) >= 1e-6
                })
            else { continue }
            let prior = events[previous]
            let gap = event.time - prior.time
            guard gap > 0, gap <= (prior.gate ?? defaultDuration) + 0.15 else { continue }
            events[index].glideFrom = prior.pitch
            events[index].glideSeconds = min(ms / 1000, max(0.005, (event.gate ?? defaultDuration) * 0.9))
        }
    }

    private static func eventSeed(_ hash: UInt64, ordinal: Int) -> UInt64 {
        var h = hash &* 0x9E37_79B9_7F4A_7C15
        h ^= UInt64(bitPattern: Int64(ordinal)) &* 0xBF58_476D_1CE4_E5B9
        h ^= h >> 31
        h = h &* 0x94D0_49BB_1331_11EB
        h ^= h >> 29
        return h == 0 ? 1 : h
    }
}
