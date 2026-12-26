import ArclightCore
import ArclightPrompts
import Foundation

// Assemble slices only after mastering once. Keep the same gain between excerpts,
// and ask once for exactly the bounded WAV that will be returned.
struct ListeningCuts {
    private static let gap = 0.15
    let windows: [AudioReviewPreparer.Window]

    init(_ value: JSONValue?, start: Double, duration: Double, scene: Scene) throws {
        func window(_ t: Double, _ d: Double) throws -> AudioReviewPreparer.Window {
            try AudioReviewPreparer.validateWindow(
                start: t, duration: d, sourceDuration: scene.duration, sourceLabel: scene.id)
        }
        guard let value else { windows = [try window(start, duration)]; return }
        guard let pairs = value.array, (2...4).contains(pairs.count) else {
            throw ToolError(
                "Use 2–4 windows per request, at most 15s including 0.15s gaps. Split additional windows into a second request."
            )
        }
        windows = try pairs.map { row in
            guard let pair = row.array, pair.count == 2, case .number(let t) = pair[0], case .number(let d) = pair[1]
            else {
                throw ToolError("Each window needs [start, duration] in seconds.")
            }
            return try window(t, d)
        }
        guard
            windows.reduce(0.0, { $0 + $1.requestedDuration }) + Self.gap * Double(windows.count - 1)
                <= AudioReviewPreparer.maximumDuration
        else {
            throw ToolError("Keep the total including 0.15s between windows within 15 seconds.")
        }
    }

    var pictureTimes: [(scene: Double, reel: Double)] {
        let count = 12 / windows.count
        var offset = 0.0
        var result: [(Double, Double)] = []
        for window in windows {
            for i in 0..<count {
                let local = (Double(i) + 0.5) * window.duration / Double(count)
                result.append((window.start + local, offset + local))
            }
            offset += window.duration + Self.gap
        }
        return result
    }

    var ranges: String {
        windows.map { "\(Format.number($0.start))–\(Format.number($0.start + $0.duration))s" }.joined(separator: ", ")
    }

    private func frames(_ w: AudioReviewPreparer.Window, _ mix: Stereo) -> Range<Int> {
        let first = min(mix.count, Int((w.start * Stereo.rate).rounded(.down)))
        return first..<min(mix.count, Int(((w.start + w.duration) * Stereo.rate).rounded(.up)))
    }

    func hasSignal(_ mix: Stereo) -> Bool {
        windows.contains { w in frames(w, mix).contains { abs(mix.l[$0] + mix.r[$0]) > 0.00003 } }
    }

    func excerpt(_ mix: Stereo, scene: Scene) throws -> AudioReviewClip {
        let label = "scene \(scene.id) mix"
        if windows.count == 1 {
            return try AudioReviewPreparer.excerpt(
                mix, label: label, start: windows[0].start, duration: windows[0].requestedDuration)
        }
        var reel = Stereo(count: 0)
        let gap = Stereo(count: Int(Self.gap * Stereo.rate))
        for w in windows {
            let range = frames(w, mix)
            guard !range.isEmpty else { throw ToolError("Empty listening window.") }
            if reel.count > 0 { reel.l += gap.l; reel.r += gap.r }
            reel.l += mix.l[range]
            reel.r += mix.r[range]
        }
        return try AudioReviewPreparer.excerpt(
            reel, label: label, start: 0, duration: min(reel.duration, AudioReviewPreparer.maximumDuration))
    }
}

// One bounded reel from bundled originals. No project store, permission or mutation.
struct FoleyTakesAudition {
    private static let gap = 0.15
    private static let maximumTakeDuration = 3.0
    private static let fade = 0.005

    let clip: AudioReviewClip
    let label: String

    init(_ value: JSONValue?) throws {
        guard let list = value?.array, (2...6).contains(list.count) else {
            throw ToolError("takes needs 2–6 distinct bundled Foley ids.")
        }
        var seen = Set<String>()
        var takes: [(id: String, asset: URL)] = []
        for item in list {
            guard case .string(let id) = item, !id.isEmpty, seen.insert(id).inserted else {
                throw ToolError("takes needs 2–6 distinct bundled Foley ids.")
            }
            guard
                let recording = Foley.recordings.first(where: { $0.id == id })?.asset ?? MotionRecording.find(id)?.asset
            else {
                let alternatives = SoundLibrary.suggestedTakes(for: id).filter { !seen.contains($0) }
                let suggestion =
                    alternatives.isEmpty ? "" : " Related local IDs: " + alternatives.joined(separator: ", ") + "."
                throw ToolError(
                    "Unknown take '\(id.prefix(96))'. Copy exact Foley or motion IDs from sound_search with source:local."
                        + suggestion)
            }
            takes.append((id, recording))
        }
        let maximumSamples = Int((AudioReviewPreparer.maximumDuration * Stereo.rate).rounded())
        let gapSamples = Int((Self.gap * Stereo.rate).rounded())
        let fairShare = (maximumSamples - gapSamples * (takes.count - 1)) / takes.count
        let limit = min(Int((Self.maximumTakeDuration * Stereo.rate).rounded()), fairShare)
        var parts: [(id: String, source: Stereo, count: Int)] = []
        for (id, recording) in takes {
            let source = try Stereo.read(recording)
            guard source.count > 0 else { throw ToolError("Bundled Foley '\(id)' has no audio.") }
            parts.append((id, source, min(source.count, limit)))
        }
        let total = parts.reduce(0) { $0 + $1.count } + gapSamples * (parts.count - 1)
        var reel = Stereo(count: total)
        var cursor = 0
        var labels: [String] = []
        for (index, part) in parts.enumerated() {
            if index > 0 { cursor += gapSamples }
            let wavStart = Double(cursor) / Stereo.rate
            reel.l.replaceSubrange(cursor..<(cursor + part.count), with: part.source.l[0..<part.count])
            reel.r.replaceSubrange(cursor..<(cursor + part.count), with: part.source.r[0..<part.count])
            if part.count < part.source.count {
                let count = min(Int((Self.fade * Stereo.rate).rounded()), part.count / 4)
                for i in 0..<count {
                    let gain = Float(i) / Float(max(1, count - 1))
                    let at = cursor + part.count - 1 - i
                    reel.l[at] *= gain
                    reel.r[at] *= gain
                }
            }
            cursor += part.count
            labels.append(
                "\(part.id) WAV \(Self.time(wavStart))–\(Self.time(Double(cursor) / Stereo.rate))s "
                    + "(source \(Self.time(0))–\(Self.time(Double(part.count) / Stereo.rate))s)")
        }
        clip = try AudioReviewPreparer.excerpt(
            reel, label: "bundled Foley takes", start: 0, duration: reel.duration)
        label =
            "Bundled Foley takes · " + labels.joined(separator: "; ") + " · \(Format.number(Self.gap))s gaps · "
            + "\(Self.time(0))–\(Self.time(Double(cursor) / Stereo.rate))s · mono"
    }

    private static func time(_ seconds: Double) -> String {
        Format.number((seconds * 1000).rounded() / 1000)
    }
}
