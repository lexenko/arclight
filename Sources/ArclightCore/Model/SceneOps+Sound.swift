import Foundation

extension SceneOps {
    public static func uniqueSoundId(_ src: String, in sounds: [AudioRef]) -> String {
        uniqueSoundId(src, taken: Set(sounds.compactMap(\.id)))
    }

    private static func uniqueSoundId(_ src: String, taken: Set<String>) -> String {
        let stem = ((src as NSString).lastPathComponent as NSString).deletingPathExtension
        return Naming.unique(Naming.slug(stem, maxWords: 3, fallback: "sound"), in: taken)
    }

    static func updateSceneAudio(_ o: [String: JSONValue], in s: inout Scene) throws {
        if let a = o["audio"] { s.audio = a == .null ? nil : try a.decoded(as: AudioRef.self).checkingEffects() }
        if let level = o["soundIntensity"] {
            s.soundIntensity = level == .null ? nil : try level.decoded(as: SoundIntensity.self)
        }
        if let mix = o["stemMix"] { s.stemMix = try stemMix(mix) }
        if let roomVal = o["room"] {
            s.room = roomVal == .null ? nil : try roomVal.decoded(as: RoomSpace.self).validated()
        }
        if let l = o["loudness"] {
            if let v = l.double, !(-40 ... -6).contains(v) {
                throw ModelError.invalid("loudness must be −40…−6 LUFS")
            }
            s.loudness = l.double
        }
        if let list = o["sounds"] {
            var out: [AudioRef] = []
            var taken = Set<String>()
            for v in list.array ?? [] {
                var r = try v.decoded(as: AudioRef.self).checkingEffects()
                if r.id?.isEmpty != false { r.id = uniqueSoundId(r.src, taken: taken) }
                if let id = r.id { taken.insert(id) }
                out.append(r)
            }
            s.sounds = out.isEmpty ? nil : out
        }
    }

    private static func stemMix(_ raw: JSONValue) throws -> [String: SoundStemMix]? {
        guard raw != .null else { return nil }
        let decoded = try raw.decoded(as: [String: SoundStemMix].self)
        var mix: [String: SoundStemMix] = [:]
        for (role, entry) in decoded {
            let valid = try entry.validated(role: role)
            if !valid.isNeutral {
                mix[role] = SoundStemMix(
                    gain: SoundStemMix.normalizedGain(valid.gain), mute: valid.isMuted ? true : nil)
            }
        }
        return mix.isEmpty ? nil : mix
    }

    static func updateStem(_ o: [String: JSONValue], in s: inout Scene) throws -> [String] {
        guard let roleRaw = o["role"]?.string, SoundStemRole(rawValue: roleRaw) != nil else {
            throw ModelError.invalid(
                "role must be one of \(SoundStemRole.ordered.map(\.rawValue).joined(separator: ", "))")
        }
        var map = s.stemMix ?? [:]
        var entry = map[roleRaw] ?? SoundStemMix()
        if let gVal = o["gain"] {
            if gVal == .null {
                entry.gain = nil
            } else {
                guard let g = gVal.double, g.isFinite, (0...4).contains(g) else {
                    throw ModelError.invalid("gain must be a finite number in 0…4")
                }
                entry.gain = SoundStemMix.normalizedGain(g)
            }
        }
        if let mVal = o["mute"] {
            if mVal == .null {
                entry.mute = nil
            } else {
                guard let m = mVal.bool else { throw ModelError.invalid("mute must be true, false, or null") }
                entry.mute = m ? true : nil
            }
        }
        map[roleRaw] = entry.isNeutral ? nil : entry
        s.stemMix = map.isEmpty ? nil : map
        return ["stem:\(roleRaw)"]
    }

    static func updateSound(_ o: [String: JSONValue], in s: inout Scene) throws {
        var list = s.sounds ?? []
        let id = o["id"]?.string ?? ""
        if o["remove"]?.bool == true {
            guard list.contains(where: { $0.id == id }) else { throw ModelError.notFound("sound '\(id)'") }
            list.removeAll { $0.id == id }
        } else if let i = list.firstIndex(where: { $0.id == id }), !id.isEmpty {
            list[i] = try mergeSound(list[i], o)
        } else {
            guard let src = o["src"]?.string, !src.isEmpty else {
                throw ModelError.invalid(
                    id.isEmpty ? "needs 'src' (a file in assets/)" : "no sound '\(id)' — give 'src' to add it")
            }
            var r = try mergeSound(AudioRef(src: src), o)
            r.id = id.isEmpty ? uniqueSoundId(src, in: list) : id
            list.append(r)
        }
        list.sort { ($0.offset ?? 0) < ($1.offset ?? 0) }
        s.sounds = list.isEmpty ? nil : list
    }

    static func mergeSound(_ r: AudioRef, _ o: [String: JSONValue]) throws -> AudioRef {
        guard var obj = try JSONValue(encoding: r).object else { return r }
        for k in [
            "src", "offset", "trim", "length", "gain", "fadeIn", "fadeOut", "mute", "pitch", "rate", "lowpass",
            "highpass", "reverb", "space", "reverse", "pan", "duck", "role", "follow", "minimumIntensity", "eq",
            "width", "automation", "send", "loop", "loopFade",
        ] {
            guard let v = o[k] else { continue }
            if k == "src", v == .null { continue }
            if k == "src", v.string != r.src { obj["phrase"] = nil }
            obj[k] = v == .null ? nil : v
        }
        if let g = obj["gain"]?.double, !(0...4).contains(g) { throw ModelError.invalid("gain must be 0…4") }
        if let p = obj["pitch"]?.double, !(-24...24).contains(p) {
            throw ModelError.invalid("pitch must be −24…24 semitones")
        }
        if let v = obj["rate"]?.double, !(0.25...4).contains(v) { throw ModelError.invalid("rate must be 0.25…4") }
        if let v = obj["reverb"]?.double, !(0...1).contains(v) { throw ModelError.invalid("reverb must be 0…1") }
        if let v = obj["pan"]?.double, !(-1...1).contains(v) { throw ModelError.invalid("pan must be −1…1") }
        if let v = obj["duck"]?.double, !(0...40).contains(v) { throw ModelError.invalid("duck must be 0…40 dB") }
        if let v = obj["send"]?.double, !(0...1).contains(v) { throw ModelError.invalid("send must be 0…1") }
        if let v = obj["loopFade"]?.double, !(0...5).contains(v) {
            throw ModelError.invalid("loopFade must be 0…5 seconds")
        }
        for k in ["lowpass", "highpass"] {
            if let v = obj[k]?.double, !(20...20000).contains(v) {
                throw ModelError.invalid("\(k) must be 20…20000 Hz")
            }
        }
        if let v = obj["space"]?.string, !ClipFX.spaces.contains(v) {
            throw ModelError.invalid("space must be one of \(ClipFX.spaces.joined(separator: ", "))")
        }
        return try JSONValue.object(obj).decoded(as: AudioRef.self).checkingEffects()
    }
}
