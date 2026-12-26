import Foundation

public enum SceneOps {
    public struct Result {
        public var scene: Scene
        public var changed: [String]
        public var summary: String
    }

    public static func apply(_ ops: [JSONValue], to scene: Scene) throws -> Result {
        var s = scene
        var changed: [String] = []
        var summary: [String] = []
        var i = 0
        while i < ops.count {
            guard let o = ops[i].object, let kind = o["op"]?.string else {
                throw ModelError.invalid("op \(i): missing 'op'")
            }
            do {
                let ids = try apply(kind, o, &s)
                changed += ids
                summary.append("\(kind) \(ids.prefix(3).joined(separator: ","))\(ids.count > 3 ? "…" : "")")
                i += 1
                if kind == "move", let anchor = ids.first {
                    let block = moveFollowers(ops[i...], after: anchor, in: &s)
                    changed += block
                    summary += block.map { "move \($0)" }
                    i += block.count
                }
            } catch {
                throw ModelError.invalid("op \(i) (\(kind)): \(error)")
            }
        }
        try s.followLayerEdits(from: scene) { target in
            throw ModelError.notFound("follow layer '\(target)'")
        }
        var seen = Set<String>()
        return Result(
            scene: s, changed: changed.filter { seen.insert($0).inserted }, summary: summary.joined(separator: "; "))
    }

    public static func uniqueId(_ base: String, in scene: Scene) -> String {
        Naming.unique(base, in: Set(scene.nodes.map(\.id)))
    }

    public static func duration(_ d: Double) throws -> Double {
        guard !d.isNaN, d <= SafeNumber.maxDuration else {
            throw ModelError.invalid("duration must be at most \(SafeNumber.describe(SafeNumber.maxDuration)) seconds")
        }
        return d
    }

    private static func apply(_ kind: String, _ o: [String: JSONValue], _ s: inout Scene) throws -> [String] {
        switch kind {
        case "add": return try add(o, in: &s)
        case "set": return try set(o, in: &s)
        case "bars": return try setBars(o, in: &s)
        case "key": return try setKeys(o, in: &s)
        case "remove": return try remove(o, in: &s)
        case "move": return try move(o, in: &s)
        case "duplicate": return try duplicate(o, in: &s)
        case "shift": return try shift(o, in: &s)
        case "scene": try updateScene(o, in: &s)
        case "sound": try updateSound(o, in: &s)
        case "marker": try updateMarker(o, in: &s)
        case "stem_mix": return try updateStem(o, in: &s)
        default:
            throw ModelError.invalid(
                "unknown op (add, set, key, remove, move, duplicate, shift, scene, marker, sound, stem_mix)")
        }
        return []
    }

    private static func updateScene(_ o: [String: JSONValue], in s: inout Scene) throws {
        if let d = o["duration"]?.double { s.duration = try duration(d) }
        if let n = o["name"] { s.name = n.string }
        if let f = o["fps"] {
            s.fps = try f.double.map { try SafeNumber.positive($0, "fps", max: SafeNumber.maxFPS) }
        }
        if let z = o["size"] {
            s.size = try z.doubles?.map { try SafeNumber.int($0, "size", in: 1...SafeNumber.maxCanvas) }
        }
        func update(_ name: String, _ value: inout Prop?) throws {
            if let raw = o[name] { value = raw == .null ? nil : try Prop(json: raw) }
        }
        try update("background", &s.background)
        try update("camera", &s.camera)
        try update("fog", &s.fog)
        try update("ambientSky", &s.ambientSky)
        try update("ambientGround", &s.ambientGround)
        try update("post", &s.post)
        try updateSceneAudio(o, in: &s)
    }

    private static func updateMarker(_ o: [String: JSONValue], in s: inout Scene) throws {
        guard let name = o["name"]?.string, !name.isEmpty else { throw ModelError.invalid("needs 'name'") }
        var list = s.markers ?? []
        list.removeAll { $0.name == name }
        if o["remove"]?.bool != true {
            guard let t = o["t"]?.double else { throw ModelError.invalid("needs 't' (seconds)") }
            list.append(Marker(name: name, t: t, color: o["color"]?.string))
        }
        list.sort { $0.t < $1.t }
        s.markers = list.isEmpty ? nil : list
    }
}
