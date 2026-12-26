import ArclightPrompts
import Foundation

/// The struck surfaces and the continuous motor excitation are sliced only at
/// authoring time. Saved projects play the printed WAV, even without the catalog.
enum ContactBank {
    struct Entry: Decodable {
        let id: String
        let frames: Int
        let contact: Int?
        let softCount: Int
    }

    private static let directory = Foley.recordings.first?.asset.deletingLastPathComponent()
        .appendingPathComponent("Contacts")
    private static let entries: [Entry] = {
        guard let directory, let data = try? Data(contentsOf: directory.appendingPathComponent("catalog.json")),
            let entries = try? JSONDecoder().decode([Entry].self, from: data)
        else { return [] }
        return entries
    }()

    // Only the signed catalog supplies paths. Cache the motor only when first used.
    static let rotor = try? load("rotor").audio

    static func load(_ id: String) throws -> (entry: Entry, audio: [Float]) {
        guard let directory, let entry = entries.first(where: { $0.id == id }) else {
            throw ModelError.invalid("Missing contact bank '\(id)'.")
        }
        let url = directory.appendingPathComponent(entry.id).appendingPathExtension("wav")
        let audio = try Stereo.read(url).l
        guard entry.frames > 0, !audio.isEmpty, audio.count.isMultiple(of: entry.frames),
            (0..<(audio.count / entry.frames)).contains(entry.softCount)
        else { throw ModelError.invalid("Invalid contact bank '\(id)'.") }
        return (entry, audio)
    }
}

enum ContactVoice: String, CaseIterable, Sendable {
    case landing, bounce, knock, latch

    fileprivate var modes: [(frequency: Double, decay: Double, weight: Double)] {
        switch self {
        case .landing: return [(73, 0.30, 1), (116, 0.19, 0.56), (298, 0.10, 0.34), (432, 0.085, 0.20)]
        case .bounce: return [(330, 0.09, 1), (770, 0.056, 0.55)]
        case .knock: return [(142, 0.17, 1), (281, 0.10, 0.74), (686, 0.065, 0.25)]
        case .latch: return [(165, 0.14, 1), (386, 0.074, 0.60), (945, 0.051, 0.32)]
        }
    }

    struct Performance {
        let voice: ContactVoice
        let contact: Int
        let frames: Int
        let audio: [Float]
        let starts: [Int]
    }

    func prepare(notes: [[Double]], effort: Double?, seeds: [UInt64]) throws -> Performance {
        let (entry, audio) = try ContactBank.load(rawValue)
        guard let contact = entry.contact, (0..<entry.frames).contains(contact) else {
            throw ModelError.invalid("Missing contact mark in '\(rawValue)'.")
        }
        let total = audio.count / entry.frames
        var starts = [Int](repeating: 0, count: notes.count)
        // Work backwards so inserting an earlier contact cannot change the takes that follow.
        // Never repeat a stroke immediately, even if two event hashes pick the same one.
        let order = notes.indices.sorted { a, b in
            notes[a][0] == notes[b][0] ? a > b : notes[a][0] > notes[b][0]
        }
        var next: Int?
        for i in order {
            let pressure = effort ?? SoundPhrase.effort(forPeakDB: notes[i][2])
            let soft = entry.softCount > 0 && pressure < 0.54
            let start = soft ? 0 : entry.softCount
            let count = soft ? entry.softCount : total - start
            var rng = SoundSynth.SplitMix(seed: seeds[i])
            var index = Int(rng.next() % UInt64(count))
            if start + index == next, count > 1 {
                index = (index + 1 + Int(rng.next() % UInt64(count - 1))) % count
            }
            next = start + index
            starts[i] = (start + index) * entry.frames
        }
        return Performance(voice: self, contact: contact, frames: entry.frames, audio: audio, starts: starts)
    }
}

extension ContactVoice.Performance {
    /// The dry attack always plays at the speed of the recording. Tuning affects only
    /// the short resonances excited by that particular impact.
    func render(index: Int, effort: Double, pitch: Double, seed: UInt64) -> Stereo {
        let sr = Stereo.rate
        var rng = SoundSynth.SplitMix(seed: seed)
        let pressure = min(1, max(0, effort + rng.noise() * 0.045))
        let start = starts[index]
        var dry = Array(audio[start..<(start + frames)])
        var body = [Float](repeating: 0, count: frames)
        for (hz, decay, amplitude) in voice.modes {
            let f = hz * exp2(pitch / 12) * (1 + rng.noise() * 0.005)
            let t60 = decay * (0.71 + 0.42 * pressure + 0.08 * rng.noise())
            let q = max(0.75, .pi * f * t60 / log(1000))
            let weight = amplitude * (1 + rng.noise() * 0.18) / sqrt(q)
            var resonator = SoundSynth.SVF()
            resonator.cutoff(f, sr: sr, q: q)
            for i in dry.indices {
                body[i] += Float(resonator.band(Double(dry[i])) * weight)
            }
        }
        let peak = body.reduce(Float(0)) { max($0, abs($1)) }
        let weight = voice == .landing ? 0.39 : (voice == .latch ? 0.22 : 0.10)
        let coupling = Float(weight * (0.39 + 0.77 * pressure)) / max(0.0001, peak)
        let color = Float(1 - exp(-2 * .pi * (3000 + 11000 * pressure * pressure) / sr))
        var soft: Float = 0
        for i in dry.indices {
            soft += color * (dry[i] - soft)
            dry[i] = soft + coupling * body[i]
        }
        return Stereo(l: dry, r: dry)
    }
}
