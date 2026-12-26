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
        let notes = writtenFrames(music, fps: fps)
        let end = scene.duration - Double(span)
        let windows = end - base > 0.5 ? [base, end] : [base]
        let evidence = windows.map {
            series(
                start: $0, seconds: span, entrances: starts, notes: notes, music: music, ambience: ambience,
                effects: effects)
        }
        let rows = evidence.map(\.row).joined(separator: "\n")
        let cue = evidence.lazy.compactMap(\.cue).first
        let counts = notes != nil ? "layer and note" : "layer"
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
        return ScorePassage(
            text: text, sampleTimes: sampleTimes(around: peak, duration: scene.duration, fps: fps, motion: motion))
    }

    /// A partial set would imply that unscored or transformed parts were silent.
    private static func writtenFrames(_ music: [SceneMix.Stem], fps: Double) -> Set<Double>? {
        guard !music.isEmpty else { return nil }
        var frames = Set<Double>()
        for stem in music {
            guard let attacks = stem.writtenStarts else { return nil }
            for t in attacks { frames.insert((t * fps).rounded() / fps) }
        }
        return frames
    }

    private static func series(
        start: Double, seconds: Int, entrances: [Double], notes: Set<Double>?,
        music: [SceneMix.Stem], ambience: [SceneMix.Stem], effects: [SceneMix.Stem]
    ) -> (row: String, cue: String?) {
        let times = (0..<seconds).map { start + Double($0) }
        func counts(_ events: [Double]) -> String {
            times.map { t in
                let window = t..<(t + 1)
                return String(events.count(where: window.contains))
            }.joined(separator: "/")
        }
        // A region can extend well beyond its last audible gesture.
        func levels(_ stems: [SceneMix.Stem]) -> [Level] {
            guard !stems.isEmpty else { return [] }
            return times.map { t in
                let first = Int((t * Stereo.rate).rounded())
                var sum = Stereo(count: Int(Stereo.rate))
                for stem in stems { sum.add(stem.audio, at: stem.start - first) }
                return Level(sum)
            }
        }
        let score = levels(music), air = levels(ambience), foley = levels(effects)
        var row = String(format: "%.2f–%.2fs", start, start + Double(seconds)) + " entrances " + counts(entrances)
        if let notes { row += ", written note starts " + counts(Array(notes)) }
        for (label, signal) in [("score", score), ("Ambience", air), ("Foley", foley)] where !signal.isEmpty {
            row += ", \(label) RMS dBFS " + signal.map(\.label).joined(separator: "/")
        }
        return (row, balanceCue(start: start, score: score, effects: foley))
    }

    private static func sampleTimes(around peak: Double, duration: Double, fps: Double, motion: [Turns]) -> [Double] {
        let last = (ceil(duration * fps) - 1) / fps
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
        return samples.sorted()
    }
}

extension SceneMix.Stem {
    /// Written timing is comparable across stems only for untransformed parts.
    /// A valid part may have no attacks inside the rendered sample range.
    package var writtenStarts: [Double]? {
        guard let phrase = ref.phrase, !phrase.notes.isEmpty,
            ref.loop != true, ref.reverse != true, (ref.rate ?? 1) == 1, (ref.pitch ?? 0) == 0
        else { return nil }
        return phrase.scheduledStarts(
            in: clip, from: Double(start) / Stereo.rate, to: Double(range.upperBound) / Stereo.rate)
    }
}
