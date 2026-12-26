import Foundation

extension Schema {
    public static func check(_ n: Node) -> [String] {
        let known = fields(for: n.type)
        var out: [String] = []
        for (name, prop) in n.props.sorted(by: { $0.key < $1.key }) where !name.hasPrefix("_") {
            guard let f = known.first(where: { $0.name == name }) else {
                out.append(
                    "unknown property '\(name)'" + suggestion(name, known.map(\.name)) + " (custom data: prefix with _)"
                )
                continue
            }
            out += checkProp(prop, f, path: name, layer: true)
        }
        if n.type == "light", case .value(.string("point"))? = n.props["kind"],
            case .value(.object)? = n.props["projector"]
        {
            out.append("projector needs a spotlight. Set kind to spot or omit kind.")
        }
        return out
    }

    public static func checkScene(_ s: Scene) -> [String] {
        var out: [String] = []
        for (name, p) in [
            ("camera", s.camera), ("fog", s.fog), ("post", s.post), ("background", s.background),
            ("ambientSky", s.ambientSky), ("ambientGround", s.ambientGround),
        ] {
            guard let p, let f = sceneFields.first(where: { $0.name == name }) else { continue }
            out += checkProp(p, f, path: name)
        }
        var names = Set<String>()
        for m in s.markers ?? [] {
            if m.name.isEmpty { out.append("markers: a marker needs a name") }
            if !names.insert(m.name).inserted { out.append("markers: duplicate name '\(m.name)'") }
            if m.t < 0 { out.append("markers.\(m.name): time must be ≥ 0") }
        }
        if let a = s.audio {
            if a.src.isEmpty { out.append("audio.src is empty") }
            if let g = a.gain, g < 0 || g > 4 { out.append("audio.gain must be 0…4") }
            if let send = a.send, !send.isFinite || send < 0 || send > 1 { out.append("audio.send must be 0…1") }
            if let lf = a.loopFade, !lf.isFinite || lf < 0 || lf > 5 { out.append("audio.loopFade must be 0…5") }
        }
        var soundIds = Set<String>()
        for (k, a) in (s.sounds ?? []).enumerated() {
            let name = "sounds.\(a.id ?? "\(k)")"
            if a.src.isEmpty { out.append("\(name).src is empty") }
            if let g = a.gain, g < 0 || g > 4 { out.append("\(name).gain must be 0…4") }
            if let l = a.length, l <= 0 { out.append("\(name).length must be > 0") }
            if let send = a.send, !send.isFinite || send < 0 || send > 1 { out.append("\(name).send must be 0…1") }
            if let lf = a.loopFade, !lf.isFinite || lf < 0 || lf > 5 { out.append("\(name).loopFade must be 0…5") }
            if let id = a.id, !soundIds.insert(id).inserted { out.append("sounds: duplicate id '\(id)'") }
        }
        if let stemMix = s.stemMix {
            for (role, mix) in stemMix.sorted(by: { $0.key < $1.key }) {
                if let g = mix.gain, !g.isFinite || g < 0 || g > 4 {
                    out.append("stemMix.\(role).gain must be 0…4")
                }
            }
        }
        if let room = s.room {
            for (field, value) in [
                ("mix", room.mix), ("size", room.size), ("damping", room.damping), ("width", room.width),
            ] {
                if let value, !value.isFinite || value < 0 || value > 1 {
                    out.append("room.\(field) must be 0…1")
                }
            }
        }
        return out
    }

    private static func checkProp(_ p: Prop, _ f: Field, path: String, layer: Bool = false) -> [String] {
        switch p {
        case .expr: return []
        case .value(let v): return checkValue(v, f, path: path, nestedKeys: layer)
        case .keys(let ks):
            if !f.animatable { return ["\(path) can't be animated — set a plain value"] }
            return ks.flatMap { checkValue($0.v, f, path: "\(path)@\(Format.number($0.t))s") }
        }
    }

    private static func checkValue(_ v: JSONValue, _ f: Field, path: String, nestedKeys: Bool = false) -> [String] {
        if case .string(let s) = v, s.hasPrefix("$") { return [] }
        if f.canDisable, v == .bool(false) { return [] }
        func bad(_ expected: String) -> [String] { ["\(path) should be \(expected), got \(v.compactDescription)"] }
        switch f.kind {
        case .number(let lo, let hi, _, _):
            guard let d = v.numberValue else { return bad("a number") }
            if let lo, d < lo - 1e-9 { return ["\(path) must be ≥ \(Format.number(lo)) (got \(Format.number(d)))"] }
            if let hi, d > hi + 1e-9 { return ["\(path) must be ≤ \(Format.number(hi)) (got \(Format.number(d)))"] }
            return []
        case .integer(let lo, let hi):
            guard let d = v.numberValue else { return bad("a whole number") }
            if let lo, d < Double(lo) { return ["\(path) must be ≥ \(lo)"] }
            if let hi, d > Double(hi) { return ["\(path) must be ≤ \(hi)"] }
            return []
        case .bool:
            if case .bool = v { return [] }
            return bad("true or false")
        case .color:
            return RGBA.parse(v) != nil ? [] : bad("a colour (\"#RRGGBB\", \"#RRGGBBAA\", a name, $token or $token@NN)")
        case .paint:
            if RGBA.parse(v) != nil { return [] }
            if let o = v.object, o["stops"] != nil, o["linear"] != nil || o["radial"] != nil { return [] }
            return bad("a colour or a gradient {linear|radial, stops}")
        case .string, .font, .asset, .symbol:
            if case .string = v { return [] }
            return bad("text")
        case .choice(let opts):
            guard let s = v.string, case .string = v else { return bad("one of " + opts.joined(separator: ", ")) }
            return opts.contains(s)
                ? []
                : ["\(path) must be one of " + opts.joined(separator: ", ") + " (got \"\(s)\")" + suggestion(s, opts)]
        case .vector(let labels, _):
            guard let a = v.array, a.count == labels.count, a.allSatisfy({ $0.numberValue != nil }) else {
                return bad("[" + labels.joined(separator: ", ") + "]")
            }
            return []
        case .numberOrVector(let labels):
            if v.numberValue != nil { return [] }
            if let a = v.array, a.count == labels.count, a.allSatisfy({ $0.numberValue != nil }) { return [] }
            return bad("a number or [" + labels.joined(separator: ", ") + "]")
        case .numberOrObject(let o):
            if v.numberValue != nil { return [] }
            return checkObject(v, o, path: path, nestedKeys: nestedKeys)
        case .object(let o):
            return checkObject(v, o, path: path, nestedKeys: nestedKeys)
        case .list(let o):
            guard let a = v.array else { return bad("a list of {\(o.name)}") }
            return a.enumerated().flatMap { checkObject($1, o, path: "\(path)[\($0)]") }
        case .easing:
            return (try? Easing(json: v)) != nil
                ? [] : bad("an easing (\(Easing.names.prefix(6).joined(separator: ", "))… or [x1,y1,x2,y2])")
        case .json:
            return []
        }
    }

    private static func checkObject(
        _ v: JSONValue, _ o: ObjectSchema, path: String, nestedKeys: Bool = false
    ) -> [String] {
        guard let obj = v.object else {
            return ["\(path) should be an object {\(o.fields.map(\.name).joined(separator: ", "))}"]
        }
        var out: [String] = []
        for (k, sub) in obj.sorted(by: { $0.key < $1.key }) where !k.hasPrefix("_") {
            guard let f = o.field(k) else {
                if k == "k", path.contains(".") {
                    out.append("\(path).k is not a supported keyframe location")
                } else if k == "k" {
                    out.append(
                        "\(path).k is not a \(o.name) setting — to keyframe \(o.name), pass ONLY {\"k\":[[t,{...}],...]} with no sibling keys"
                    )
                } else {
                    out.append("\(path).\(k) is not a \(o.name) setting" + suggestion(k, o.fields.map(\.name)))
                }
                continue
            }
            if let p = try? Prop(json: sub), case .expr = p { continue }
            if nestedKeys, f.kind.isNumeric, case .keys(let ks)? = try? Prop(json: sub) {
                if !f.animatable { out.append("\(path).\(k) can't be animated — set a plain value"); continue }
                out += ks.flatMap { checkValue($0.v, f, path: "\(path).\(k)@\(Format.number($0.t))s") }
                continue
            }
            var errs = checkValue(sub, f, path: "\(path).\(k)")
            if sub.object?["k"] != nil, !errs.isEmpty {
                // Object interpolation belongs to the layer/scene property, even for a
                // deeply nested value such as effects.dropShadow.blur.
                let property = path.prefix { $0 != "." && $0 != "@" }
                errs[0] += " (keyframe the whole \(property) object as {\"k\":[[t,{...}],...]}, not individual fields)"
            }
            out += errs
        }
        return out
    }

    static func suggestion(_ s: String, _ options: [String]) -> String {
        let l = s.lowercased()
        let best = options.map { ($0, levenshtein(l, $0.lowercased())) }.min { $0.1 < $1.1 }
        guard let (name, d) = best, d <= max(2, s.count / 3) else { return "" }
        return " — did you mean '\(name)'?"
    }

    private static func levenshtein(_ a: String, _ b: String) -> Int {
        let a = Array(a), b = Array(b)
        if a.isEmpty { return b.count }
        if b.isEmpty { return a.count }
        var prev = Array(0...b.count)
        for i in 1...a.count {
            var cur = [i] + Array(repeating: 0, count: b.count)
            for j in 1...b.count {
                cur[j] = min(prev[j] + 1, cur[j - 1] + 1, prev[j - 1] + (a[i - 1] == b[j - 1] ? 0 : 1))
            }
            prev = cur
        }
        return prev[b.count]
    }
}

extension JSONValue {
    var numberValue: Double? { if case .number(let d) = self { return d }; return nil }

    var compactDescription: String {
        let s = JSONFormat.compactString(self) ?? "?"
        return s.count > 40 ? String(s.prefix(37)) + "…" : s
    }
}
