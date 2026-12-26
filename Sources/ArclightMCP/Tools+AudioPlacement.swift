import ArclightCore
import Foundation

extension MCPServer {
    /// Only these properties are copied to AudioRef. Routing and automatic
    /// leveling belong to the tool call and never become clip properties.
    private static let clipProps: [String: JSONValue] = [
        "gain": prop("number", "0…4"),
        "fadeIn": prop("number", "s"),
        "fadeOut": prop("number", "s"),
        "pitch": prop("number", "Semitones −24…24"),
        "rate": prop("number", "0.25…4 speed (changes the played length)"),
        "lowpass": prop("number", "Hz"),
        "highpass": prop("number", "Hz"),
        "reverb": prop("number", "0…1"),
        "space": prop("string", nil, extra: ["enum": .array(ClipFX.spaces.map { .string($0) })]),
        "reverse": prop("boolean", "Play backwards"),
        "pan": prop("number", "−1…1"),
        "duck": prop("number", "0…40 dB under speech"),
        "mute": prop("boolean", "Place silent"),
        "trim": prop("number", "Source trim s"), "length": prop("number", "Playback length s"),
        "follow": prop(
            "string", "Scene sound only. Follow this layer id when its start moves, preserving the timing offset."),
        "minimumIntensity": prop(
            "string",
            "Scene sounds only. Keep anchors sparse (default), support balanced and optional fills full. Independent of gain.",
            extra: ["enum": ["sparse", "balanced", "full"]]),
        "role": prop("string", "voice/music/ambience/sfx"), "width": prop("number", "Stereo 0…2"),
        "eq": prop("array", "[low,mid,high] dB", extra: ["items": ["type": "number"]]),
        "automation": prop(
            "array", "[seconds,gain] pairs", extra: ["items": ["type": "array", "items": ["type": "number"]]]),
    ]

    static let placeFields = Set(clipProps.keys)
    static let placeProps: [String: JSONValue] = clipProps.merging([
        "scene": prop("string", "Scene id"),
        "at": prop("number", "Start s"),
        "as": prop("string", nil, extra: ["enum": ["sound", "audio"]]),
        "id": prop("string"),
        "level": prop(
            "number",
            "dB relative to the reference. Effects follow quieter background music when no reference is set. Otherwise −16 LUFS. Overrides gain."
        ),
    ]) { _, routing in routing }

    static func with(place extra: [String: JSONValue]) -> [String: JSONValue] {
        placeProps.merging(extra) { $1 }
    }

    struct BedMeasurement {
        let revision: AudioFileRevision
        let ref: AudioRef
        let duration: Double
        let span: Range<Int>
        let level: Double
    }

    // Measure the existing bed once per edit. A short, bright accent should not
    // inherit the delivery loudness target when the music is deliberately quiet.
    func musicBaseline(in scene: Scene, assets: URL, range: Range<Int>) -> Double? {
        for ref in scene.arrangedSounds where ref.role == "music" && ref.mute != true && !ref.src.isEmpty {
            let url = SceneAudio.url(ref, assets: assets)
            guard let revision = AudioFileRevision(url) else { continue }
            if let cached = lastBed, cached.ref == ref, cached.revision == revision,
                cached.duration == scene.duration
            {
                if cached.span.overlaps(range) { return cached.level }
                continue
            }
            guard let duration = SceneAudio.info(url)?.duration, duration <= 180,
                let file = try? Stereo.read(url),
                let stem = SceneMix.stem(ref, file: file, duration: scene.duration),
                stem.range.overlaps(range)
            else { continue }
            let level = Loudness.integrated(Loudness.kWeighted(stem.audio))
            guard level > -70 else { continue }
            if AudioFileRevision(url) == revision {
                lastBed = BedMeasurement(
                    revision: revision, ref: ref, duration: scene.duration, span: stem.range, level: level)
            }
            return level
        }
        return nil
    }

    func place(_ asset: String, _ a: [String: JSONValue], store s: ProjectStore, defaultAs: String) throws -> [String] {
        var fields: [String: JSONValue] = ["src": .string(asset)]
        for k in Self.placeFields { if let v = a[k], v != .null { fields[k] = v } }
        if let at = a["at"]?.double, at != 0 { fields["offset"] = .number(at) }
        var candidate = try JSONValue.object(fields).decoded(as: AudioRef.self)
        candidate.gain = 1
        let played = SceneAudio.url(candidate, assets: s.assetsURL)
        guard let sid = a["scene"]?.string else {
            let head = (try? AudioDescriptors.measure(played)).map { ["measured: " + $0.line] } ?? []
            return head + [
                "not placed: add it with scene_apply {\"op\":\"sound\",\"src\":\"\(asset)\",\"offset\":t} or {\"op\":\"scene\",\"audio\":{\"src\":\"\(asset)\"}}"
            ]
        }
        let scene = try s.scene(sid)
        let at = a["at"]?.double ?? 0
        let file = try Stereo.read(played)
        let slice = SceneMix.stem(candidate, file: file, duration: scene.duration)
        let measured = slice.map { AudioDescriptors.measure($0.audio) }
        let mode = a["as"]?.string ?? (scene.audio != nil && defaultAs == "audio" ? "sound" : defaultAs)
        let refLufs = mode == "audio" ? nil : referenceLoudness(scene, assets: s.assetsURL)
        var bed: Double?
        if let lv = a["level"]?.double, let m = measured, m.momentaryMax > -100, mode != "audio" {
            if refLufs == nil, candidate.role != "music", candidate.role != "voice", let slice {
                bed = musicBaseline(in: scene, assets: s.assetsURL, range: slice.range)
            }
            let baseline = refLufs ?? min(-16, bed ?? -16)
            let g = pow(10, (baseline + lv - m.momentaryMax) / 20)
            fields["gain"] = .number(min(4, max(0, g)).rounded(places: 3))
        }
        let (op, label) = try Self.placementOperation(
            asset: asset, mode: mode, id: a["id"]?.string, fields: fields, scene: scene)
        let applied = try SceneOps.apply([op], to: scene)
        let saved = try saveValidated(applied.scene, store: s, expectedRev: scene.rev, summary: "add \(label)")
        let voice = scene.audio?.role == nil || scene.audio?.role == "voice" ? refLufs : nil
        let report = PlacementReport(
            fields: fields, mode: mode, measured: measured, clip: slice?.clip, voice: voice, bed: bed)
        return report.lines(label: label, at: at, before: scene, saved: saved)
    }

    private func referenceLoudness(_ scene: Scene, assets: URL) -> Double? {
        guard let ref = scene.audio, ref.mute != true,
            let file = try? Stereo.read(SceneAudio.url(ref, assets: assets)),
            let stem = SceneMix.stem(ref, file: file, duration: scene.duration, isRef: true)
        else { return nil }
        let level = Loudness.integrated(Loudness.kWeighted(stem.audio))
        return level > -100 ? level : nil
    }

    private static func placementOperation(
        asset: String, mode: String, id: String?, fields: [String: JSONValue], scene: Scene
    ) throws -> (JSONValue, String) {
        if mode == "audio" {
            guard fields["follow"] == nil else { throw ModelError.invalid("Use follow on sound clips only") }
            let label = scene.audio.map { "scene audio (replaced \($0.src))" } ?? "scene audio"
            return (["op": "scene", "audio": .object(fields)], label)
        }
        let sound = id ?? SceneOps.uniqueSoundId(asset, in: scene.sounds ?? [])
        var op = fields
        op["op"] = "sound"
        op["id"] = .string(sound)
        return (.object(op), "sound \(sound)")
    }

    private struct PlacementReport {
        let fields: [String: JSONValue]
        let mode: String
        let measured: AudioDescriptors?
        let clip: AudioClip?
        let voice: Double?
        let bed: Double?

        func lines(label: String, at: Double, before scene: Scene, saved: Scene) -> [String] {
            let head =
                measured.map { ["Audible slice at unity, before ducking, measured: " + $0.line] }
                ?? ["Warning: this clip falls outside the audible range. Check at, trim and length."]
            var lines = head + ["\(label) at \(Format.number(at))s in \(scene.id) (rev \(saved.rev))"]
            if mode == "audio", let old = scene.audio {
                var restore = "{\"src\":\"\(old.src)\""
                if let o = old.offset, o != 0 { restore += ",\"offset\":\(Format.number(o))" }
                restore += "}"
                lines.append(
                    "WARNING: this replaced the scene audio '\(old.src)' — the previous voiceover is out of the scene (its file stays in assets/). Restore it with scene_apply {\"scene\":\"\(scene.id)\",\"ops\":[{\"op\":\"scene\",\"audio\":\(restore)}]}, or place the new file as a sound (as:\"sound\") to keep both."
                )
            }
            if fields["mute"]?.bool == true { lines.append("note: placed muted — it stays silent until mute:false") }
            if let m = measured, mode != "audio" {
                let g = fields["gain"]?.double ?? 1
                let lvl = (m.momentaryMax + 20 * log10(max(g, 1e-6))).rounded(places: 1)
                var l = "level in the mix before ducking \(Format.number(lvl)) LUFS at gain \(Format.number(g))"
                if let r = voice {
                    let d = (lvl - r).rounded(places: 1)
                    l +=
                        d >= 0
                        ? ": \(Format.number(d)) dB OVER the scene audio (\(Format.number(r.rounded(places: 1))) LUFS) — too loud for an effect under a voice"
                        : ": \(Format.number(-d)) dB under the scene audio (\(Format.number(r.rounded(places: 1))) LUFS)"
                }
                if let bed { l += " · overlapping music \(Format.number(bed.rounded(places:1))) LUFS" }
                if g >= 3.99 { l += " (gain is at its limit of 4)" }
                lines.append(l + ". Run mix_check when the sound edits are done.")
            }
            if let clip, clip.end > saved.duration + 0.05, mode == "audio" {
                lines.append(
                    "note: the audio ends at \(Format.number(clip.end.rounded(places: 1)))s, the scene \(Format.number(saved.duration))s — it is cut at the scene end (fadeOut softens it), or lengthen the scene"
                )
            }
            if let m = measured {
                let sug = SoundAudit.suggestions(
                    m, fields: fields, refLufs: voice,
                    isMusic: fields["role"]?.string == "music")
                if !sug.isEmpty { lines.append("suggestions (not applied): " + sug.joined(separator: "; ")) }
            }
            if mode == "sound" {
                lines += MCPServer.repetitionNotes(saved.audibleClips)
            }
            return lines
        }
    }
}
