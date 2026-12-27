import Accelerate
import Foundation

extension SoundPhrase {
    struct RenderedNote {
        let audio: Stereo
        let pre: Int
        let count: Int
    }

    func renderNotes(_ events: [Note], voice: BuiltInVoice?, takes: [Take], limit: Int) throws -> Stereo {
        switch voice {
        case .contact(let instrument):
            let contacts = try instrument.prepare(notes: notes, effort: effort, seeds: events.map(\.seed))
            return try mix(events, limit: limit) { note in
                let audio = contacts.render(index: note.index, effort: note.effort, pitch: note.pitch, seed: note.seed)
                let count = note.frameCount(pre: contacts.contact, limit: limit)
                return RenderedNote(audio: audio, pre: contacts.contact, count: min(count, audio.count))
            }
        case .played(let instrument):
            var originals: [URL: Stereo] = [:]
            // Alternate successive strokes of each written pitch independently.
            // Reordering chord tones must not change another line's bowing.
            var strokes: [Int: Int] = [:]
            let ordered = instrument == .spiccato ? events.sorted { $0.beat < $1.beat } : events
            return try mix(ordered, limit: limit) { note in
                let key = Int(note.pitch.rounded())
                let stroke = strokes[key, default: 0]
                if instrument == .spiccato { strokes[key] = stroke + 1 }
                let audio = try instrument.render(
                    midi: note.pitch, gate: note.gate ?? instrument.defaultDuration, effort: note.effort,
                    seed: note.seed,
                    glideFrom: note.glideFrom, glideSeconds: note.glideSeconds, limit: limit - note.beat,
                    cache: &originals, stroke: stroke)
                return RenderedNote(audio: audio, pre: 0, count: audio.count)
            }
        case .synth(let synth):
            // A synth already has the requested attack built into its envelope.
            return try mix(events, limit: limit, customAttack: false) { note in
                let available = Double(limit - note.beat) / Stereo.rate
                guard available > 0.01 else { throw note.missedClip }
                let audio = SynthNote(synth, note: note, available: available).render(translate: translate)
                return RenderedNote(audio: audio, pre: 0, count: min(audio.count, limit - note.beat))
            }
        case nil:
            var samples = SamplePlayer(phrase: self, takes: takes)
            return try mix(events, limit: limit) { try samples.render($0, limit: limit) }
        }
    }

    private func mix(
        _ events: [Note], limit: Int, customAttack: Bool = true, render: (Note) throws -> RenderedNote
    ) throws -> Stereo {
        var budget = Int(480 * Stereo.rate)
        var output = Stereo(count: 0)
        for note in events {
            let part = try render(note)
            budget -= part.count
            guard budget >= 0 else { throw ModelError.invalid("Split this dense phrase into shorter parts.") }
            guard part.count > part.pre, note.beat < limit else { throw note.missedClip }
            part.add(note, attack: customAttack ? note.attack : nil, to: &output)
        }
        return output
    }
}

extension SoundPhrase.Note {
    /// Preserve pre-roll before the contact and end at the earlier of the gate and clip end.
    func frameCount(pre: Int, limit: Int) -> Int {
        pre + min(gateSamples ?? limit, limit - beat)
    }
}

private extension SoundPhrase.RenderedNote {
    func add(_ note: SoundPhrase.Note, attack: Double?, to output: inout Stereo) {
        let start = note.beat - pre
        let pan = note.pan
        let first = max(0, -start)
        // Measure only the audible region. A louder hit later in a recording or cache
        // reuse after a longer note must not change the level of this gesture.
        let peak = max(vDSP.maximumMagnitude(audio.l[first..<count]), vDSP.maximumMagnitude(audio.r[first..<count]))
        let volume = Float(pow(10, note.peakDB / 20)) / max(0.0001, peak)
        let left = volume * Float(sqrt(1 - pan)), right = volume * Float(sqrt(1 + pan))
        let extra = start + count - output.count
        if extra > 0 {
            output.l.append(contentsOf: repeatElement(0, count: extra))
            output.r.append(contentsOf: repeatElement(0, count: extra))
        }
        let fade = max(1, min(3600, (count - pre) / 4))
        let attackFrames = attack.map { max(48, min(count - first, Int(($0 * Stereo.rate).rounded()))) }
        for i in first..<count {
            let atk: Float
            if let attackFrames, i - first < attackFrames {
                let x = Double(i - first) / Double(attackFrames)
                atk = Float(0.5 - 0.5 * cos(.pi * x))
            } else {
                atk = min(1, Float(i - first) / 48)
            }
            let edge = min(atk, Float(count - 1 - i) / Float(fade))
            output.l[start + i] += audio.l[i] * left * edge
            output.r[start + i] += audio.r[i] * right * edge
        }
    }
}
