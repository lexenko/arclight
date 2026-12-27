import ArclightPrompts
import Foundation

/// Separately named performances keep the original one-shot instruments and their recipes intact.
enum PlayedInstrument: String, Codable, CaseIterable, Sendable {
    case upright, arco, spiccato, violins, horn
    case nylon, steel, sax, harmonica, vibraphone, kalimba

    var pitchRange: ClosedRange<Double> {
        switch self {
        case .upright: return 35...87
        case .arco: return 34...55
        case .spiccato: return 34...85
        case .violins: return 53...85
        case .horn: return 41...62
        case .nylon, .steel: return 40...84
        case .sax: return 44...80
        case .harmonica: return 48...96
        case .vibraphone: return 55...89
        case .kalimba: return 44...79
        }
    }

    var defaultDuration: Double {
        switch self {
        case .upright: return 6
        case .arco: return 3.6
        case .spiccato: return 0.48
        case .violins: return 3.2
        case .horn: return 2.8
        case .nylon, .steel: return 3.8
        case .sax, .harmonica: return 2.9
        case .vibraphone: return 3.5
        case .kalimba: return 1.8
        }
    }

    private struct Take: Decodable {
        enum Layer: String, Decodable { case soft, firm }

        let id: String
        let voice: PlayedInstrument
        let root: Int
        let tuning: Double
        let layer: Layer
        let softOnly: Bool?
    }

    // The resource directory comes from a signed instrument entry. No part of the path comes from
    // the document, including the performance name. Each layer is decoded only on first use in a part.
    private static let folder = InstrumentTake.all.first?.asset.deletingLastPathComponent()
        .appendingPathComponent("Performances")
    private static let takes: [Take] = {
        guard let folder, let data = try? Data(contentsOf: folder.appendingPathComponent("catalog.json")),
            let rows = try? JSONDecoder().decode([Take].self, from: data)
        else { return [] }
        return rows
    }()

    /// Each take runs once. Bow changes and hammer decays keep their own timing.
    private struct Player {
        let source: Stereo
        let increment: Double
        var position = 0.0

        init(_ take: Take, midi: Double, cache: inout [URL: Stereo]) throws {
            guard let folder = PlayedInstrument.folder else { throw ModelError.invalid("Missing instrument library.") }
            let url = folder.appendingPathComponent(take.id).appendingPathExtension("flac")
            if cache[url] == nil { cache[url] = try Stereo.read(url) }
            guard let audio = cache[url], audio.count > 4 else {
                throw ModelError.invalid("Invalid performance take '\(take.id)'.")
            }
            source = audio
            increment = exp2((midi - Double(take.root) - take.tuning) / 12)
        }

        var frames: Int { Int(ceil(Double(source.count) / increment)) }

        mutating func next(pitch: Double) -> (Float, Float) {
            let n = source.count
            guard position < Double(n) else { return (0, 0) }
            let i = Int(position)
            let u = Float(position - Double(i))
            let before = max(0, i - 1)
            let after = min(n - 1, i + 1), last = min(n - 1, i + 2)
            position += increment * pitch
            func interpolate(_ x: [Float]) -> Float {
                let a = x[before], b = x[i], c = x[after], d = x[last]
                let c2 = 2 * a - 5 * b + 4 * c - d
                let c3 = 3 * (b - c) + d - a
                return b + 0.5 * u * (c - a + u * (c2 + u * c3))
            }
            return (interpolate(source.l), interpolate(source.r))
        }
    }

    func render(
        midi: Double, gate: Double, effort: Double, seed: UInt64, glideFrom: Double?, glideSeconds: Double,
        limit: Int, cache: inout [URL: Stereo], stroke: Int = 0
    ) throws -> Stereo {
        let takes = Self.takes.filter { $0.voice == self }
        guard let nearest = takes.min(by: { abs(Double($0.root) - midi) < abs(Double($1.root) - midi) }),
            abs(Double(nearest.root) - midi) <= 2.5
        else { throw ModelError.invalid("Missing \(rawValue) layers near MIDI \(Format.number(midi)).") }
        func take(_ layer: Take.Layer) -> Take? {
            let variants = takes.filter { $0.root == nearest.root && $0.layer == layer }
            return variants.isEmpty ? nil : variants[stroke % variants.count]
        }
        guard let soft = take(.soft) else {
            throw ModelError.invalid("Missing soft \(rawValue) layer at MIDI \(nearest.root).")
        }
        let firm = take(.firm)
        guard firm != nil || soft.softOnly == true else {
            throw ModelError.invalid("Missing firm \(rawValue) layer at MIDI \(soft.root).")
        }
        let sr = Stereo.rate
        var rng = SoundSynth.SplitMix(seed: seed)
        let touch = min(1, max(0, effort + rng.noise() * 0.035))
        // Use a single hammer attack. Crossfade the section takes for bow pressure,
        // keeping the upper register gentle even at forte.
        let bowLimit = min(0.68, max(0, 0.68 - 0.0825 * (midi - 43)))
        let blend = self == .arco && firm != nil ? min(bowLimit, max(0, (touch - 0.32) / 0.56)) : 0
        // Use one recorded stroke, bow section or breath. Layering two attacks
        // can blur the beat, especially across the short notes of a fast figure.
        let single = self != .arco && touch > 0.64 ? firm ?? soft : soft
        var player = try Player(single, midi: midi, cache: &cache)
        var second: Player?
        if let firm, blend > 0 { second = try Player(firm, midi: midi, cache: &cache) }
        let angle = blend * .pi / 2
        let firstGain = second == nil ? Float(1) : Float(cos(angle))
        let secondGain = Float(sin(angle))
        let hold = Int((gate * sr).rounded())
        let release: Double
        switch self {
        case .upright: release = 0.18 + 0.32 * min(1, (88 - midi) / 51)
        case .arco: release = 0.34 + 0.14 * (1 - touch)
        case .spiccato: release = 0.21
        case .violins: release = 0.36
        case .horn: release = 0.26
        case .nylon: release = 0.17
        case .steel: release = 0.22
        case .sax: release = 0.16
        case .harmonica: release = 0.11
        case .vibraphone: release = 0.29
        case .kalimba: release = 0.18
        }
        let decay = max(1, Int((release * sr).rounded()))
        let count = min(limit, hold + decay, max(player.frames, second?.frames ?? 0))
        guard count > 1 else { throw ModelError.invalid("Instrument misses the clip.") }
        var out = Stereo(count: count)
        let connected = (self == .arco || self == .violins) && glideFrom != nil && glideSeconds > 0
        let glide = connected ? Int(glideSeconds * sr) : 0
        let bend = min(2, max(-2, (glideFrom ?? midi) - midi))
        // Join the live portion of the next sustain, leaving enough overlap for its predecessor.
        if connected {
            player.position = 0.22 * sr
            second?.position = player.position
        }
        let attack = connected ? max(48, min(glide, Int(sr * 0.09))) : 0
        let color = Float(1 - exp(-2 * .pi * (self == .upright ? 1450 : 1100) / sr))
        let treble: Float
        switch self {
        case .upright: treble = Float(0.32 + 0.8 * touch)
        // A lighter pluck keeps the body of the note and softens the attack.
        case .nylon, .steel, .kalimba: treble = Float(0.25 + 0.78 * touch)
        default: treble = Float(0.58 + 0.36 * touch)
        }
        var lowL: Float = 0, lowR: Float = 0
        for i in 0..<count {
            var pitch = 1.0
            if i < glide {
                let x = Double(i) / Double(glide)
                pitch = exp2(bend * (1 - x * x * (3 - 2 * x)) / 12)
            }
            var (l, r) = player.next(pitch: pitch)
            if let extra = second?.next(pitch: pitch) {
                l = l * firstGain + extra.0 * secondGain
                r = r * firstGain + extra.1 * secondGain
            }
            lowL += color * (l - lowL)
            lowR += color * (r - lowR)
            let damping = max(0, Float(i - hold) / Float(decay))
            let edge = i < attack ? Float(i) / Float(attack) : 1
            let gain = edge * (1 - damping) * (1 - damping)
            let openness = treble * (1 - damping)
            out.l[i] = gain * (lowL + openness * (l - lowL))
            out.r[i] = gain * (lowR + openness * (r - lowR))
        }
        return out
    }
}
