import Foundation

extension SceneOps {
    public static func setProp(
        _ scene: inout Scene, id: String, prop: String, value: JSONValue, localTime t: Double,
        ease: Easing? = nil
    ) {
        editKey(&scene, id: id, prop: prop, value: value, time: t, ease: ease, toggle: false)
    }

    public static func toggleKey(
        _ scene: inout Scene, id: String, prop: String, current: JSONValue, localTime t: Double
    ) {
        editKey(&scene, id: id, prop: prop, value: current, time: t, ease: nil, toggle: true)
    }

    private static func editKey(
        _ scene: inout Scene, id: String, prop: String, value: JSONValue, time: Double, ease: Easing?, toggle: Bool
    ) {
        guard let i = scene.nodes.firstIndex(where: { $0.id == id }) else { return }
        let t = time.rounded(places: 3)
        guard case .keys(var keys)? = scene.nodes[i].props[prop] else {
            scene.nodes[i].props[prop] = toggle ? .keys([Keyframe(t: t, v: value)]) : .value(value)
            return
        }
        if let k = keys.firstIndex(where: { abs($0.t - t) < 1e-4 }) {
            if toggle {
                keys.remove(at: k)
            } else {
                keys[k].v = value
                if let ease { keys[k].ease = ease }
            }
        } else {
            keys.append(Keyframe(t: t, v: value, ease: ease ?? keys.last?.ease))
            keys.sort { $0.t < $1.t }
        }
        scene.nodes[i].props[prop] = keys.isEmpty ? .value(value) : .keys(keys)
    }

    static func setKeys(_ o: [String: JSONValue], in s: inout Scene) throws -> [String] {
        guard let id = o["id"]?.string, let prop = o["prop"]?.string, let keys = o["keys"]?.array else {
            throw ModelError.invalid("needs id, prop, keys")
        }
        let i = try index(s, id)
        let new = try keys.map(Keyframe.init(json:))
        var existing: [Keyframe] = []
        if o["replace"]?.bool != true {
            switch s.nodes[i].props[prop] {
            case .keys(let ks)?: existing = ks
            case .value(let v)?: existing = [Keyframe(t: 0, v: v)]
            default: break
            }
        }
        let newTimes = Set(new.map(\.t))
        s.nodes[i].props[prop] = .keys((existing.filter { !newTimes.contains($0.t) } + new).sorted { $0.t < $1.t })
        return [id]
    }
}
