import CoreText
import Foundation

public enum Outline {
    public static func scene(_ s: Scene, project: Project) -> String {
        let (w, h) = project.size(for: s)
        var out =
            "scene \(s.id)\(s.name.map { " \"\($0)\"" } ?? "")  \(Format.number(s.duration))s  \(w)x\(h)@\(Format.number(s.fps ?? project.fps))"
        if let bg = s.background { out += "  bg=\(short(bg))" }
        out += "  rev \(s.rev)  \(s.nodes.count) nodes\n"
        if let ms = s.markers, !ms.isEmpty {
            out += "markers: " + ms.map { "\($0.name)@\(Format.number($0.t))" }.joined(separator: ", ") + "\n"
        }
        func extras(_ a: AudioRef) -> String {
            var e: [String] = []
            func add(_ k: String, _ v: Double?) { if let v { e.append("\(k) \(Format.number(v))") } }
            add("gain", a.gain); add("trim", a.trim); add("length", a.length); add("fadeIn", a.fadeIn)
            add("fadeOut", a.fadeOut); add("pitch", a.pitch); add("rate", a.rate); add("lowpass", a.lowpass)
            add("highpass", a.highpass); add("reverb", a.reverb); add("pan", a.pan); add("duck", a.duck)
            if let s = a.space, a.reverb != nil { e.append(s) }
            add("send", a.send)
            if a.loop == true {
                e.append("loop")
                add("loopFade", a.loopFade)
            }
            if a.reverse == true { e.append("reversed") }
            if a.mute == true { e.append("muted") }
            return e.isEmpty ? "" : " (" + e.joined(separator: ", ") + ")"
        }
        if let a = s.audio {
            out += "audio: \(a.src) at \(Format.number(a.offset ?? 0))s\(extras(a))\n"
        }
        if let l = s.loudness { out += "loudness: export at \(Format.number(l)) LUFS\n" }
        if let room = s.room {
            out += "room: \(room.preset.rawValue) mix \(Format.number(room.effectiveMix))\n"
        }
        if let mix = s.stemMix, !mix.isEmpty {
            let parts = SoundStemRole.ordered.compactMap { role -> String? in
                guard let entry = mix[role.rawValue], !entry.isNeutral else { return nil }
                var desc: [String] = []
                if let g = entry.gain { desc.append(AudioClip.dB(g)) }
                if entry.isMuted { desc.append("muted") }
                return "\(role.rawValue)(\(desc.joined(separator: ", ")))"
            }
            if !parts.isEmpty { out += "stemMix: \(parts.joined(separator: ", "))\n" }
        }
        if let ss = s.sounds, !ss.isEmpty {
            out +=
                "sounds:\n"
                + ss.map { a in "  \(a.id ?? "?")=\(a.src)@\(Format.number(a.offset ?? 0))\(extras(a))" }.joined(
                    separator: "\n") + "\n"
        }
        for (k, p) in [
            ("camera", s.camera), ("fog", s.fog), ("ambientSky", s.ambientSky), ("ambientGround", s.ambientGround),
            ("post", s.post),
        ] {
            guard let p else { continue }
            out += "\(k): " + (p.isAnimated ? "(animated, \(p.keyCount) keys) " : "") + compact(p.json) + "\n"
        }
        let ids = Set(s.nodes.map(\.id))
        var children: [String: [Node]] = [:]
        for n in s.nodes { children[n.parent.flatMap { ids.contains($0) ? $0 : nil } ?? "", default: []].append(n) }
        func walk(_ parent: String, _ depth: Int) {
            for n in children[parent] ?? [] {
                out += String(repeating: "  ", count: depth) + node(n) + "\n"
                walk(n.id, depth + 1)
            }
        }
        walk("", 0)
        return out
    }

    public static func node(_ n: Node) -> String {
        var parts = [n.id, n.type]
        if let s = n.start ?? n.end.map({ _ in 0 }) {
            parts.append("[\(Format.number(s))-\(n.end.map(Format.number) ?? "end")]")
        }
        var animated: [String] = []
        for k in n.props.keys.sorted() {
            switch n.props[k]! {
            case .value(let v): parts.append("\(k)=\(short(.value(v)))")
            case .keys(let ks): animated.append("\(k)(k\(ks.count))")
            case .expr: animated.append("\(k)(expr)")
            }
        }
        if !animated.isEmpty { parts.append("~ " + animated.joined(separator: " ")) }
        return parts.joined(separator: " ")
    }

    static func short(_ p: Prop) -> String {
        guard case .value(let v) = p else { return "~" }
        let s: String
        switch v {
        case .string(let x): s = x.contains(" ") || x.isEmpty ? "\"\(x)\"" : x
        case .number(let d): s = Format.number(d)
        default: s = JSONFormat.compactString(v) ?? "?"
        }
        return s.count > 48 ? String(s.prefix(45)) + "…" : s
    }

    static func compact(_ v: JSONValue) -> String {
        let s = JSONFormat.compactString(v) ?? "?"
        return s.count > 160 ? String(s.prefix(157)) + "…" : s
    }
}

public enum Fonts {
    public static func exists(_ name: String) -> Bool { TextLayout.fontExists(name) }

    public static func list(query: String?, cyrillic: Bool) -> [String] {
        let names = (CTFontManagerCopyAvailablePostScriptNames() as? [String]) ?? []
        let q = query?.lowercased()
        return names.filter { name in
            if let q, !q.isEmpty, !name.lowercased().contains(q) { return false }
            if name.hasPrefix(".") { return false }
            if cyrillic {
                let f = CTFontCreateWithName(name as CFString, 12, nil)
                let set = CTFontCopyCharacterSet(f) as CharacterSet
                return set.contains(Unicode.Scalar(0x0416)!)
            }
            return true
        }.sorted()
    }
}
