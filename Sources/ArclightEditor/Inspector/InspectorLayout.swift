import ArclightCore
import Foundation

enum InspectorLayout {
    struct Group {
        let title: String
        let names: [String]
    }

    static let groups: [String: [Group]] = [
        "text": [
            Group(
                title: "Text",
                names: [
                    "text", "font", "size", "color", "align", "tracking", "lineHeight", "uppercase", "maxWidth",
                    "valign", "runs",
                ]),
            Group(title: "Number", names: ["value", "decimals", "tabular", "thousands"]),
            Group(title: "Text motion", names: ["reveal", "textChange", "textAccent"]),
        ],
        "shape": [
            Group(title: "Shape", names: ["shape", "width", "height", "radius", "c1", "c2", "to", "cap"]),
            Group(title: "Fill & stroke", names: ["fill", "stroke", "strokeWidth", "trim"]),
        ],
        "image": [
            Group(title: "Image", names: ["src", "width", "height"]),
            Group(title: "Relief (3D)", names: ["depth", "depthAmount", "segments"]),
        ],
        "repeater": [
            Group(
                title: "Layout",
                names: ["layout", "cols", "rows", "spacing", "jitter", "count", "area", "radius", "points", "seed"]),
            Group(title: "Copies", names: ["items", "color", "facing", "rim", "rimColor"]),
            Group(title: "Per copy", names: ["instance"]),
            Group(title: "Floor & light", names: ["ground", "ambient", "pool", "contact", "cone", "shadow", "beam"]),
        ],
        "light": [Group(title: "Light", names: ["pool", "beam"])],
        "box": [
            Group(title: "Box", names: ["size", "color", "inside", "shade", "light"]),
            Group(title: "Faces", names: ["front", "back", "left", "right", "top", "bottom"]),
        ],
        "model": [
            Group(title: "Model", names: ["src", "size", "pivot"]),
            Group(title: "Look", names: ["color", "material", "shade", "rim", "light"]),
            Group(title: "Animation", names: ["clip", "clipSpeed", "clipOffset", "clipLoop", "clipTime"]),
        ],
    ]

    static func sections(for type: String) -> [(String, [Field])] {
        let own = Schema.node(type)?.fields ?? []
        guard let gs = groups[type], !gs.isEmpty else {
            return own.isEmpty ? [] : [(Schema.node(type)?.label ?? type, own)]
        }
        var used = Set<String>()
        var out: [(String, [Field])] = gs.map { g in
            let fs = g.names.compactMap { n in own.first { $0.name == n } }
            used.formUnion(fs.map(\.name))
            return (g.title, fs)
        }
        let rest = own.filter { !used.contains($0.name) }
        if !rest.isEmpty { out[out.count - 1].1 += rest }
        return out.filter { !$0.1.isEmpty }
    }

    static func relevant(_ f: Field, _ n: Node) -> Bool {
        if n.props[f.name] != nil { return true }
        func mode(_ k: String, _ def: String) -> String { n.props[k]?.rawValue(at: 0)?.string ?? def }
        switch n.type {
        case "shape":
            let shape = mode("shape", "rect")
            switch f.name {
            case "c1", "c2": return shape == "bezier"
            case "to", "trim", "cap": return shape == "line" || shape == "bezier"
            case "width", "height", "fill": return shape != "line" && shape != "bezier"
            case "radius": return shape == "rect"
            default: return true
            }
        case "repeater":
            let layout = mode("layout", "grid")
            switch f.name {
            case "cols", "rows", "spacing", "jitter": return layout == "grid"
            case "count": return layout == "scatter" || layout == "ring"
            case "area": return layout == "scatter"
            case "radius": return layout == "ring"
            case "points": return layout == "points"
            default: return true
            }
        case "text":
            if ["decimals", "tabular", "thousands", "value"].contains(f.name) {
                return (n.props["text"]?.rawValue(at: 0)?.string ?? "").contains("{v}")
            }
            return true
        default:
            return true
        }
    }
}
