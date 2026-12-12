import ArclightCore
import Foundation

extension JSONValue {
    func value(at path: [String]) -> JSONValue? {
        guard let head = path.first else { return self }
        let rest = Array(path.dropFirst())
        switch self {
        case .object(let o): return o[head]?.value(at: rest)
        case .array(let a):
            guard let i = Int(head), a.indices.contains(i) else { return nil }
            return a[i].value(at: rest)
        default: return nil
        }
    }

    func setting(path: [String], to v: JSONValue?) -> JSONValue {
        guard let head = path.first else { return v ?? .null }
        let rest = Array(path.dropFirst())
        if case .array(var a) = self, let i = Int(head) {
            guard i >= 0 else { return self }
            if i < a.count {
                if rest.isEmpty, v == nil { a.remove(at: i) } else { a[i] = a[i].setting(path: rest, to: v) }
            } else if let v {
                while a.count < i { a.append(.null) }
                a.append(JSONValue.null.setting(path: rest, to: v))
            }
            return .array(a)
        }
        var o = object ?? [:]
        if rest.isEmpty {
            o[head] = v
        } else if let child = o[head] {
            o[head] = child.setting(path: rest, to: v)
        } else if let v {
            o[head] = JSONValue.object([:]).setting(path: rest, to: v)
        }
        return .object(o)
    }
}

extension Prop {
    func rawValue(at t: Double) -> JSONValue? {
        switch self {
        case .value(let v): return v
        case .expr: return nil
        case .keys(let ks):
            guard let first = ks.first else { return nil }
            if let k = ks.first(where: { abs($0.t - t) < 1e-4 }) { return k.v }
            if t <= first.t || ks.count == 1 { return first.v }
            guard let last = ks.last, t < last.t else { return ks.last!.v }
            let j = ks.firstIndex { $0.t > t }!
            let a = ks[j - 1], b = ks[j]
            let u = (t - a.t) / max(b.t - a.t, 1e-9)
            return Evaluator.lerp(a.v, b.v, (b.ease ?? .linear).apply(u))
        }
    }

    func key(at t: Double, fps: Double) -> Keyframe? {
        guard case .keys(let ks) = self else { return nil }
        return ks.first { abs($0.t - t) < 0.5 / fps }
    }

    func setting(path: [String], to v: JSONValue?, at t: Double) -> Prop? {
        let ft = (t * 1000).rounded() / 1000
        switch self {
        case .keys(var ks):
            if path.isEmpty, v == nil { return nil }
            if v == nil {
                for k in ks.indices { ks[k].v = ks[k].v.setting(path: path, to: nil) }
                return .keys(ks)
            }
            if let k = ks.firstIndex(where: { abs($0.t - ft) < 1e-4 }) {
                ks[k].v = ks[k].v.setting(path: path, to: v)
            } else {
                let base = rawValue(at: ft) ?? .null
                ks.append(Keyframe(t: ft, v: base.setting(path: path, to: v), ease: ks.last?.ease))
                ks.sort { $0.t < $1.t }
            }
            return .keys(ks)
        case .value(let cur):
            if path.isEmpty { return v.map { .value($0) } }
            return .value(cur.setting(path: path, to: v))
        case .expr:
            if path.isEmpty { return v.map { .value($0) } }
            return .value(JSONValue.object([:]).setting(path: path, to: v))
        }
    }

    func togglingKey(at t: Double, current: JSONValue) -> Prop {
        let ft = (t * 1000).rounded() / 1000
        switch self {
        case .keys(var ks):
            if let k = ks.firstIndex(where: { abs($0.t - ft) < 1e-4 }) {
                ks.remove(at: k)
                return ks.isEmpty ? .value(current) : .keys(ks)
            }
            ks.append(Keyframe(t: ft, v: current, ease: ks.last?.ease)); ks.sort { $0.t < $1.t }
            return .keys(ks)
        default:
            return .keys([Keyframe(t: ft, v: current)])
        }
    }

    func settingEase(_ e: Easing, at t: Double, fps: Double) -> Prop {
        guard case .keys(var ks) = self, let k = ks.firstIndex(where: { abs($0.t - t) < 0.5 / fps }) else {
            return self
        }
        ks[k].ease = e
        return .keys(ks)
    }

    func mergingKeys(_ new: [Keyframe]) -> Prop {
        guard let lo = new.map(\.t).min(), let hi = new.map(\.t).max() else { return self }
        var ks: [Keyframe]
        switch self {
        case .keys(let old): ks = old.filter { $0.t < lo - 1e-4 || $0.t > hi + 1e-4 }
        default: ks = []
        }
        ks += new
        return .keys(ks.sorted { $0.t < $1.t })
    }
}

extension JSONValue {
    var nestedExpr: String? {
        guard let o = object, o.count == 1, let s = o["expr"]?.string else { return nil }
        return s
    }
}
