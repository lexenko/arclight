import Foundation

/// Measured sync between exact visual contact times and transient attacks in an isolated
/// render of selected audible clips. Positive milliseconds mean the attack is later than
/// the expected contact.
public struct SoundSync: Equatable, Sendable {
    public static let defaultToleranceMs = 65.0
    public static let maxContacts = 128
    public static let maxClips = 32
    public static let minToleranceMs = 1.0
    public static let maxToleranceMs = 500.0
    public static let maxWindowSeconds = 120.0

    public var times: [Double]
    public var ids: [String]
    public var toleranceMs: Double
    public var toleranceSeconds: Double { toleranceMs / 1000 }

    public init(times: [Double], ids: [String], toleranceMs: Double = SoundSync.defaultToleranceMs) {
        self.times = times
        self.ids = ids
        self.toleranceMs = toleranceMs
    }

    public init(json: JSONValue) throws {
        guard let object = json.object else {
            throw ModelError.invalid(
                "sync needs an object: {times:[scene seconds], ids:[audible clip ids], toleranceMs?:1…500}.")
        }
        let allowed: Set<String> = ["times", "ids", "toleranceMs"]
        if let unknown = object.keys.sorted().first(where: { !allowed.contains($0) }) {
            throw ModelError.invalid("sync.\(unknown) is not supported (allowed: times, ids, toleranceMs).")
        }
        guard let values = object["times"]?.array else {
            throw ModelError.invalid("sync.times must be an array of expected visual contact times in scene seconds.")
        }
        guard !values.isEmpty, values.count <= Self.maxContacts else {
            throw ModelError.invalid("sync.times needs 1…\(Self.maxContacts) contact times.")
        }
        var times: [Double] = []
        times.reserveCapacity(values.count)
        for (index, value) in values.enumerated() {
            guard case .number(let t) = value, t.isFinite else {
                throw ModelError.invalid("sync.times[\(index)] must be a finite number of scene seconds.")
            }
            guard t >= 0 else {
                throw ModelError.invalid("sync.times[\(index)] must be 0 or later.")
            }
            if let previous = times.last, t <= previous {
                throw ModelError.invalid("sync.times must be strictly increasing; check sync.times[\(index)].")
            }
            times.append(t)
        }
        guard let clipValues = object["ids"]?.array else {
            throw ModelError.invalid("sync.ids must be an array of audible clip ids.")
        }
        guard !clipValues.isEmpty, clipValues.count <= Self.maxClips else {
            throw ModelError.invalid("sync.ids needs 1…\(Self.maxClips) clip ids.")
        }
        var ids: [String] = []
        var seen = Set<String>()
        for (index, value) in clipValues.enumerated() {
            guard case .string(let raw) = value, !raw.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            else {
                throw ModelError.invalid("sync.ids[\(index)] must be a non-empty clip id.")
            }
            guard raw.count <= 128 else {
                throw ModelError.invalid("sync.ids[\(index)] is too long (maximum 128 characters).")
            }
            guard seen.insert(raw).inserted else {
                throw ModelError.invalid("sync.ids repeats '\(raw)'.")
            }
            ids.append(raw)
        }
        var toleranceMs = Self.defaultToleranceMs
        if let raw = object["toleranceMs"], raw != .null {
            guard case .number(let value) = raw, value.isFinite else {
                throw ModelError.invalid("sync.toleranceMs must be a finite number.")
            }
            guard (Self.minToleranceMs...Self.maxToleranceMs).contains(value) else {
                throw ModelError.invalid(
                    "sync.toleranceMs must be \(Format.number(Self.minToleranceMs))…\(Format.number(Self.maxToleranceMs)) ms."
                )
            }
            toleranceMs = value
        }
        self.init(times: times, ids: ids, toleranceMs: toleranceMs)
    }
}

public struct SoundSyncReport: Equatable, Sendable {
    public struct Contact: Equatable, Sendable {
        public var time: Double
        public var attack: Double?
        public var deltaMs: Double?
        public var nearestExtraAttack: Double?
        public var nearestExtraDeltaMs: Double?

        public var matched: Bool { attack != nil }
    }

    public var contacts: [Contact]
    public var attacks: [Double]
    public var extraAttacks: [Double]
    public var ids: [String]
    public var toleranceMs: Double
    public var window: ClosedRange<Double>

    public var unmatchedContacts: [Contact] { contacts.filter { !$0.matched } }
    public var hasProblems: Bool { !unmatchedContacts.isEmpty || !extraAttacks.isEmpty }

    public var text: String {
        var lines = [
            "sync: \(contacts.count) contact\(contacts.count == 1 ? "" : "s"), \(attacks.count) attack\(attacks.count == 1 ? "" : "s") in \(Self.seconds(window.lowerBound))–\(Self.seconds(window.upperBound))s · tolerance ±\(Format.number(toleranceMs)) ms · isolated clips: \(ids.joined(separator: ", "))"
        ]
        for contact in contacts {
            if let attack = contact.attack, let deltaMs = contact.deltaMs {
                lines.append(
                    "  contact \(Self.seconds(contact.time))s → attack \(Self.seconds(attack))s: \(Self.signedMs(deltaMs)) (within tolerance)"
                )
            } else {
                var line =
                    "  contact \(Self.seconds(contact.time))s → unmatched (no attack within ±\(Format.number(toleranceMs)) ms)"
                if let extra = contact.nearestExtraAttack, let delta = contact.nearestExtraDeltaMs {
                    line += "; nearest extra attack \(Self.seconds(extra))s: \(Self.signedMs(delta))"
                }
                lines.append(line)
            }
        }
        if attacks.isEmpty {
            lines.append("  no transient attacks detected in the isolated selected clips in this window")
        }
        for attack in extraAttacks {
            let nearest = contacts.min { abs($0.time - attack) < abs($1.time - attack) }
            let delta = nearest.map { (attack - $0.time) * 1000 }
            lines.append(
                "  extra attack \(Self.seconds(attack))s"
                    + (nearest.flatMap { c in
                        delta.map { " (nearest contact \(Self.seconds(c.time))s: \(Self.signedMs($0)))" }
                    } ?? "")
            )
        }
        if hasProblems {
            let unmatched = unmatchedContacts.count
            let extra = extraAttacks.count
            var parts: [String] = []
            if unmatched > 0 { parts.append("\(unmatched) unmatched contact\(unmatched == 1 ? "" : "s")") }
            if extra > 0 { parts.append("\(extra) extra attack\(extra == 1 ? "" : "s")") }
            lines.append("sync result: " + parts.joined(separator: ", "))
        } else {
            lines.append(
                "sync result: ok — all \(contacts.count) contact\(contacts.count == 1 ? "" : "s") matched within ±\(Format.number(toleranceMs)) ms, no extra attacks"
            )
        }
        return lines.joined(separator: "\n")
    }

    public static func signedMs(_ value: Double) -> String {
        let rounded = Int(value.rounded())
        return String(format: "%+d ms", rounded)
    }

    private static func seconds(_ value: Double) -> String {
        String(format: "%.3f", value)
    }
}

public enum SoundSyncMeasure {
    /// Measure sync against the isolated rendered audio of the requested audible clips.
    public static func evaluate(
        _ request: SoundSync, scene: Scene, rendered: SceneMix.Rendered, assets: URL? = nil
    ) throws -> SoundSyncReport {
        for (index, t) in request.times.enumerated() {
            guard t <= scene.duration + 1e-6 else {
                throw ModelError.invalid(
                    "sync.times[\(index)] \(Format.number(t))s is outside scene '\(scene.id)' (0–\(Format.number(scene.duration))s)."
                )
            }
        }
        let tolerance = request.toleranceMs / 1000
        // Keep a fixed diagnostic margin around the contact series so a gross lag
        // (e.g. 410 ms) inside the relevant window is still reported as an extra attack.
        let context = max(tolerance, 0.5)
        let relStart = max(0, (request.times.first ?? 0) - context)
        let relEnd = min(scene.duration, (request.times.last ?? 0) + context)
        guard relEnd >= relStart else {
            throw ModelError.invalid("sync has an empty relevant window in scene '\(scene.id)'.")
        }
        let span = relEnd - relStart
        guard span <= SoundSync.maxWindowSeconds else {
            throw ModelError.invalid(
                "sync relevant window spans \(Format.number(span.rounded(places: 1)))s; the maximum is \(Format.number(SoundSync.maxWindowSeconds))s. Split the contacts or measure a shorter passage."
            )
        }

        _ = try selectedClips(request, scene: scene, rendered: rendered)
        let selectedIDs = Set(request.ids)
        let selectedStems = rendered.stems.filter { selectedIDs.contains($0.id) }
        let presentIDs = Set(selectedStems.map(\.id))
        for id in request.ids where !presentIDs.contains(id) {
            throw ModelError.invalid(
                "sync.ids: '\(id)' has no audible audio in scene '\(scene.id)' at the scene time range."
            )
        }

        let rate = Stereo.rate
        let preRoll = 0.1, postRoll = 0.1
        let analysisStart = max(0, relStart - preRoll)
        let analysisEnd = min(scene.duration, relEnd + postRoll)
        let sceneSamples = Int((scene.duration * rate).rounded())
        let startSample = max(0, Int((analysisStart * rate).rounded()))
        let endSample = min(sceneSamples, Int((analysisEnd * rate).rounded()))
        guard endSample > startSample else {
            return SoundSyncReport(
                contacts: request.times.map { .init(time: $0) }, attacks: [], extraAttacks: [], ids: request.ids,
                toleranceMs: request.toleranceMs, window: relStart...relEnd)
        }
        var isolated = Stereo(count: endSample - startSample)
        for stem in selectedStems {
            let lo = max(startSample, stem.start)
            let hi = min(endSample, stem.start + stem.audio.count)
            guard hi > lo else { continue }
            for i in lo..<hi {
                let dst = i - startSample, src = i - stem.start
                isolated.l[dst] += stem.audio.l[src]
                isolated.r[dst] += stem.audio.r[src]
            }
        }
        let suppressedStarts = continuationBoundaries(selectedStems)
        let baseTime = Double(startSample) / rate
        let detected = detectAttacks(in: isolated, baseTime: baseTime, suppressedStarts: suppressedStarts)
        let attacks = detected.filter { $0 >= relStart - 1e-6 && $0 <= relEnd + 1e-6 }
        let report = match(request, attacks: attacks, window: relStart...relEnd)
        return report
    }

    private static func selectedClips(
        _ request: SoundSync, scene: Scene, rendered: SceneMix.Rendered
    ) throws -> [Scene.ResolvedClip] {
        func key(_ ref: AudioRef, isReference: Bool) -> String {
            isReference ? "audio" : (ref.id ?? ref.src)
        }
        var all: Set<String> = []
        var muted: Set<String> = []
        var intensityExcluded: Set<String> = []
        var emptySource: Set<String> = []
        var audible: [String: [Scene.ResolvedClip]] = [:]
        if let ref = scene.audio {
            let k = key(ref, isReference: true)
            all.insert(k)
            if ref.mute == true || scene.isStemMuted(for: ref, isReference: true) { muted.insert(k) }
            if ref.src.isEmpty { emptySource.insert(k) }
        }
        for ref in scene.sounds ?? [] {
            let k = key(ref, isReference: false)
            all.insert(k)
            if ref.mute == true || scene.isStemMuted(for: ref, isReference: false) {
                muted.insert(k)
            } else if !scene.includesSound(ref) {
                intensityExcluded.insert(k)
            }
            if ref.src.isEmpty { emptySource.insert(k) }
        }
        for entry in scene.resolvedAudibleClips() {
            let k = key(entry.ref, isReference: entry.isReference)
            audible[k, default: []].append(entry)
        }
        var out: [Scene.ResolvedClip] = []
        for id in request.ids {
            guard all.contains(id) else {
                throw ModelError.invalid("sync.ids: '\(id)' is not a clip in scene '\(scene.id)'.")
            }
            guard let clips = audible[id], !clips.isEmpty else {
                if muted.contains(id) {
                    throw ModelError.invalid(
                        "sync.ids: '\(id)' is muted in scene '\(scene.id)'; select only audible clips.")
                }
                if intensityExcluded.contains(id) {
                    throw ModelError.invalid(
                        "sync.ids: '\(id)' is excluded by sound intensity in scene '\(scene.id)'; select only audible clips."
                    )
                }
                if emptySource.contains(id) {
                    throw ModelError.invalid("sync.ids: '\(id)' has no audio source in scene '\(scene.id)'.")
                }
                throw ModelError.invalid("sync.ids: '\(id)' is not audible in scene '\(scene.id)'.")
            }
            out += clips
        }
        let selectedSources = Set(out.map(\.ref.src))
        let missing = rendered.missing.filter { selectedSources.contains($0) }
        if !missing.isEmpty {
            throw ModelError.invalid(
                "sync: selected clip audio is missing or unreadable: \(missing.joined(separator: ", "))."
            )
        }
        return out
    }

    private static func match(
        _ request: SoundSync, attacks: [Double], window: ClosedRange<Double>
    ) -> SoundSyncReport {
        let contacts = request.times
        let tolerance = request.toleranceSeconds
        let n = contacts.count, m = attacks.count
        let cols = m + 1
        var counts = [Int](repeating: 0, count: (n + 1) * cols)
        var costs = [Double](repeating: 0, count: (n + 1) * cols)
        var choice = [UInt8](repeating: 0, count: (n + 1) * cols)
        func better(_ c1: Int, _ cost1: Double, _ c2: Int, _ cost2: Double) -> Bool {
            c1 != c2 ? c1 > c2 : cost1 < cost2 - 1e-12
        }
        if n > 0, m > 0 {
            for i in 1...n {
                for j in 1...m {
                    let idx = i * cols + j
                    let skipContact = (i - 1) * cols + j
                    var bestCount = counts[skipContact]
                    var bestCost = costs[skipContact]
                    var decision: UInt8 = 1
                    let skipAttack = i * cols + (j - 1)
                    if better(counts[skipAttack], costs[skipAttack], bestCount, bestCost) {
                        bestCount = counts[skipAttack]
                        bestCost = costs[skipAttack]
                        decision = 2
                    }
                    let delta = attacks[j - 1] - contacts[i - 1]
                    if abs(delta) <= tolerance + 1e-9 {
                        let diagonal = (i - 1) * cols + (j - 1)
                        let candidateCount = counts[diagonal] + 1
                        let candidateCost = costs[diagonal] + abs(delta)
                        if better(candidateCount, candidateCost, bestCount, bestCost) {
                            bestCount = candidateCount
                            bestCost = candidateCost
                            decision = 0
                        }
                    }
                    counts[idx] = bestCount
                    costs[idx] = bestCost
                    choice[idx] = decision
                }
            }
        }
        var assigned = [Double?](repeating: nil, count: n)
        var extras: [Double] = []
        var i = n, j = m
        while i > 0 || j > 0 {
            if i > 0, j > 0 {
                let idx = i * cols + j
                switch choice[idx] {
                case 0:
                    assigned[i - 1] = attacks[j - 1]
                    i -= 1
                    j -= 1
                case 2:
                    extras.append(attacks[j - 1])
                    j -= 1
                default:
                    i -= 1
                }
            } else if j > 0 {
                extras.append(attacks[j - 1])
                j -= 1
            } else {
                i -= 1
            }
        }
        extras.reverse()
        let extraSorted = extras.sorted()
        var rows: [SoundSyncReport.Contact] = []
        for (index, contact) in contacts.enumerated() {
            if let attack = assigned[index] {
                rows.append(
                    .init(
                        time: contact, attack: attack, deltaMs: (attack - contact) * 1000, nearestExtraAttack: nil,
                        nearestExtraDeltaMs: nil))
            } else {
                let nearest = extraSorted.min {
                    let d0 = abs($0 - contact), d1 = abs($1 - contact)
                    return d0 == d1 ? $0 < $1 : d0 < d1
                }
                rows.append(
                    .init(
                        time: contact, attack: nil, deltaMs: nil, nearestExtraAttack: nearest,
                        nearestExtraDeltaMs: nearest.map { ($0 - contact) * 1000 }))
            }
        }
        return SoundSyncReport(
            contacts: rows, attacks: attacks, extraAttacks: extraSorted, ids: request.ids,
            toleranceMs: request.toleranceMs, window: window)
    }

    private static func continuationBoundaries(_ stems: [SceneMix.Stem]) -> [Double] {
        let rate = Stereo.rate
        var out: [Double] = []
        for stem in stems {
            let clip = stem.clip
            let filePos = clip.filePosition(at: clip.audibleStart)
            guard filePos > 0.02 else { continue }
            let n = min(stem.audio.count, Int((0.02 * rate).rounded()))
            let firstN = min(stem.audio.count, max(1, Int((0.002 * rate).rounded())))
            guard n > 0, firstN > 0 else { continue }
            func rms(_ range: Range<Int>) -> Double {
                var e = 0.0
                for i in range { e += Double(stem.audio.l[i] * stem.audio.l[i] + stem.audio.r[i] * stem.audio.r[i]) }
                return (e / Double(range.count * 2)).squareRoot()
            }
            let head = rms(0..<firstN)
            var peak = 0.0
            var offset = 0
            while offset < n {
                let end = min(n, offset + max(1, Int((0.001 * rate).rounded())))
                peak = max(peak, rms(offset..<end))
                offset = end
            }
            guard peak > 0, head >= peak * 0.35 else { continue }
            out.append(Double(stem.start) / rate)
        }
        return out
    }

    /// Detect sharp transient attacks in rendered isolated audio. Frames are 1 ms;
    /// a candidate needs a clear rise over the preceding 20 ms and must reach its
    /// local peak within 40 ms. Slowly fading sounds do not count as attacks.
    public static func detectAttacks(
        in audio: Stereo, baseTime: Double = 0, suppressedStarts: [Double] = []
    ) -> [Double] {
        let rate = Stereo.rate
        let hop = Int(rate / 1000)
        guard hop > 0, audio.count >= hop else { return [] }
        let frames = audio.count / hop
        var rms = [Double](repeating: 0, count: frames)
        var prefix = [Double](repeating: 0, count: frames + 1)
        var globalPeak = 0.0
        for k in 0..<frames {
            let start = k * hop
            var energy = 0.0
            for i in start..<(start + hop) {
                let l = Double(audio.l[i]), r = Double(audio.r[i])
                energy += l * l + r * r
            }
            let value = (energy / Double(hop * 2)).squareRoot()
            rms[k] = value
            prefix[k + 1] = prefix[k] + value * value
            globalPeak = max(globalPeak, value)
        }
        guard globalPeak > 1e-5 else { return [] }
        let floor = max(globalPeak * 0.005, 1e-5)
        let minGapFrames = 50
        let maxRiseFrames = 40
        var attacks: [Double] = []
        var nextAllowed = 0
        var k = 0
        while k < frames {
            if k >= nextAllowed, rms[k] >= floor {
                let baseCount = min(20, k)
                let base: Double
                if baseCount > 0 {
                    base = ((prefix[k] - prefix[k - baseCount]) / Double(baseCount)).squareRoot()
                } else {
                    base = 0
                }
                let rises = base < 1e-9 ? rms[k] >= floor : rms[k] >= base * 2.5
                if rises {
                    let look = min(frames, k + 81)
                    var peakIndex = k
                    var localPeak = rms[k]
                    if look > k + 1 {
                        for p in (k + 1)..<look where rms[p] > localPeak {
                            localPeak = rms[p]
                            peakIndex = p
                        }
                    }
                    var crossIndex: Int?
                    let frameThreshold = localPeak * 0.05
                    for p in k...peakIndex where rms[p] >= frameThreshold {
                        crossIndex = p
                        break
                    }
                    let riseFrames = peakIndex - k
                    if let cross = crossIndex, riseFrames <= maxRiseFrames {
                        let sampleThreshold = max(localPeak * 0.05, floor * 0.5, base * 1.5)
                        var onsetSample: Int?
                        let lo = cross * hop
                        let hi = min(audio.count, lo + hop)
                        for sample in lo..<hi {
                            let v = max(abs(audio.l[sample]), abs(audio.r[sample]))
                            if Double(v) >= sampleThreshold {
                                onsetSample = sample
                                break
                            }
                        }
                        if let onsetSample {
                            let t = baseTime + Double(onsetSample) / rate
                            let suppressed = suppressedStarts.contains { abs($0 - t) <= 0.003 }
                            if !suppressed {
                                attacks.append(t)
                                nextAllowed = k + minGapFrames
                                k = nextAllowed
                                continue
                            }
                            nextAllowed = k + minGapFrames
                        }
                    }
                }
            }
            k += 1
        }
        return attacks
    }
}
