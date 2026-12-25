import Accelerate
import Foundation

/// Editing evidence only. Layer entrances can be invisible, and a held chord can change character.
public struct ScorePassage: Sendable {
    public let text: String
    public let sampleTimes: [Double]

    static func entrances(_ scene: Scene, fps: Double) -> [Double] {
        let frames = scene.nodes.compactMap { node -> Double? in
            guard node.type != "group", let t = node.start, t > 0, t < scene.duration,
                (node.end ?? scene.duration) > t
            else { return nil }
            return ceil(t * fps) / fps
        }
        return Set(frames).sorted()
    }

    static func burst(_ starts: [Double]) -> Double? {
        var best = 3, left = 0
        var time: Double?
        for i in starts.indices {
            while starts[i] - starts[left] >= 1 - 1e-9 { left += 1 }
            if i - left + 1 > best {
                best = i - left + 1
                time = starts[left]
            }
        }
        return time
    }

    public static func review(_ scene: Scene, fps: Double, rendered: SceneMix.Rendered) -> ScorePassage? {
        guard (5...180).contains(scene.duration), fps.isFinite, fps >= 1 else { return nil }
        let music = rendered.stems.filter { $0.ref.role == "music" }
        let effects = rendered.stems.filter {
            SoundStemRole.resolve($0.ref.role, isReference: $0.isReference) == .sfx
        }
        let ambience = rendered.stems.filter { $0.ref.role == "ambience" }
        guard !music.isEmpty || !effects.isEmpty || !ambience.isEmpty else { return nil }
        let starts = entrances(scene, fps: fps)
        let motion = turns(scene, fps: fps)
        // Without music, follow movement rather than assuming a stack of graphic
        // entrances needs synchronized physical sound.
        let moving = motion.first?.times.suffix(3).first
        guard let peak = (music.isEmpty ? nil : burst(starts)) ?? moving else { return nil }
        // A cascade may reach its full size well after the last layer enters.
        let span = min(6, Int(scene.duration))
        let base = min(max(0, peak - 2), scene.duration - Double(span))
        var notes = Set<Double>()
        let recipes =
            !music.isEmpty
            && music.allSatisfy {
                $0.ref.phrase?.notes.isEmpty == false && $0.ref.loop != true && $0.ref.reverse != true
                    && ($0.ref.rate ?? 1) == 1 && ($0.ref.pitch ?? 0) == 0
            }
        if recipes {
            for stem in music {
                guard let phrase = stem.ref.phrase else { continue }
                let unit = phrase.bpm.map { 60 / $0 } ?? 1
                for note in phrase.notes {
                    guard let beat = note.first else { continue }
                    let t = stem.clip.offset + beat * unit - stem.clip.trim
                    if t >= Double(stem.start) / Stereo.rate && t < Double(stem.range.upperBound) / Stereo.rate {
                        notes.insert((t * fps).rounded() / fps)
                    }
                }
            }
        }
        // Sample the rendered signals. A region may extend well beyond its last audible gesture.
        func level(_ stems: [SceneMix.Stem], first: Int) -> Level {
            var sum = Stereo(count: Int(Stereo.rate))
            let window = first..<(first + sum.count)
            for stem in stems {
                let range = stem.range.clamped(to: window)
                guard !range.isEmpty else { continue }
                let source = range.lowerBound - stem.start
                let destination = range.lowerBound - first
                func add(_ input: [Float], to output: inout [Float]) {
                    // The clipped range bounds both offsets. vDSP supports an in-place sum.
                    guard source + range.count <= input.count else { return }
                    input.withUnsafeBufferPointer { samples in
                        output.withUnsafeMutableBufferPointer { buffer in
                            let dst = buffer.baseAddress! + destination
                            vDSP_vadd(samples.baseAddress! + source, 1, dst, 1, dst, 1, vDSP_Length(range.count))
                        }
                    }
                }
                add(stem.audio.l, to: &sum.l)
                add(stem.audio.r, to: &sum.r)
            }
            return Level(sum)
        }
        var cue: String?
        func series(_ start: Double, seconds: Int) -> String {
            var levels = [Level](), fxLevels = [Level](), airLevels = [Level](), entries = [String](),
                events = [String]()
            for step in 0..<seconds {
                let t = start + Double(step)
                let window = t..<(t + 1)
                entries.append(String(starts.filter(window.contains).count))
                events.append(String(notes.filter(window.contains).count))
                let first = Int((t * Stereo.rate).rounded())
                if !music.isEmpty { levels.append(level(music, first: first)) }
                if !ambience.isEmpty { airLevels.append(level(ambience, first: first)) }
                if !effects.isEmpty { fxLevels.append(level(effects, first: first)) }
            }
            if cue == nil { cue = balanceCue(start: start, score: levels, effects: fxLevels) }
            return String(format: "%.2f–%.2fs", start, start + Double(seconds)) + " entrances "
                + entries.joined(separator: "/")
                + (recipes ? ", written note starts " + events.joined(separator: "/") : "")
                + (levels.isEmpty ? "" : ", score RMS dBFS " + levels.map(\.label).joined(separator: "/"))
                + (airLevels.isEmpty ? "" : ", Ambience RMS dBFS " + airLevels.map(\.label).joined(separator: "/"))
                + (fxLevels.isEmpty ? "" : ", Foley RMS dBFS " + fxLevels.map(\.label).joined(separator: "/"))
        }
        let tail = span
        let end = scene.duration - Double(tail)
        let rows = series(base, seconds: span) + (end - base > 0.5 ? "\n" + series(end, seconds: tail) : "")
        let counts = recipes ? "layer and note" : "layer"
        var text =
            "Passages · successive seconds, distinct \(counts) start frames, stem levels before room and master. Verify against picture.\n"
            + rows + motionAdvice(motion, hasMusic: !music.isEmpty)
        if music.isEmpty {
            text +=
                "\nDoes the sound carry the action through the turn? Preserve intentional quiet and offscreen causes."
        } else {
            if !effects.isEmpty {
                text +=
                    "\n"
                    + (cue
                        ?? "Check Foley gaps and re-entries against ongoing action. A quiet interval may be deliberate.")
            }
            text +=
                "\nCheck through the visible peak. More notes or level can hide static harmony or a buried lead. Compare stopping at the first resolution with the full ending. What does any return add?"
        }
        let last = (ceil(scene.duration * fps) - 1) / fps
        let times = [-1.0, -0.25, 0.25, 0.75, 1.25, 2.0, 2.5, 3.0, 3.75].map { delta in
            min(last, max(0, ((peak + delta) * fps).rounded() / fps))
        }
        var samples = Set(times)
        if let lead = motion.first {
            // Keep the broad cut review intact. Reserve up to three local samples
            // for reversals, including movement after the last new layer appears.
            let anchors = lead.times.suffix(3).map { min(last, ($0 * fps).rounded() / fps) }
            for t in anchors where samples.allSatisfy({ abs($0 - t) > 1.01 / fps }) {
                if samples.count >= 9,
                    let replace = samples.sorted().filter({ sample in
                        anchors.allSatisfy { abs($0 - sample) > 1.01 / fps }
                    }).min(by: { abs($0 - t) < abs($1 - t) })
                {
                    samples.remove(replace)
                }
                samples.insert(t)
            }
        }
        return ScorePassage(text: text, sampleTimes: samples.sorted())
    }
}
