import Foundation
import simd

extension LayoutAudit {
    /// The expected values come from the brief, independently of the authored layers.
    /// Axis coordinates are in delivery pixels, after transforms.
    package struct BarScale: Decodable {
        struct Row: Decodable {
            let bar: String
            let label: String
            let value: Double
        }

        let zero: Double
        let end: Double
        let maximum: Double
        let vertical: Bool?
        let from: Double?
        let rows: [Row]
        let decimals: Int
        let suffix: String?
        let prefix: String?

        package static func checkFields(_ raw: JSONValue, editing: Bool = false) throws {
            let common = ["zero", "end", "maximum", "vertical", "rows", "decimals", "suffix", "prefix"]
            let allowed = Set(common + (editing ? ["op", "grow", "labelGap"] : ["from"]))
            guard let fields = raw.object, Set(fields.keys).isSubset(of: allowed), let items = raw["rows"]?.array,
                items.allSatisfy({ Set($0.object?.keys.map { $0 } ?? []) == ["bar", "label", "value"] })
            else {
                throw ModelError.invalid("Expected bar scale fields \(allowed.sorted()) and rows of {bar,label,value}")
            }
        }

        func length(_ row: Row) -> Double { (row.value / maximum) * (end - zero) }

        func display(_ row: Row) -> String {
            (prefix ?? "") + String(format: "%.\(decimals)f", row.value) + (suffix ?? "")
        }

        @discardableResult
        func validate(scene: Scene, last: Double) throws -> [(row: Row, bar: Int, label: Int)] {
            guard maximum.isFinite, maximum > 0, zero.isFinite, end.isFinite, zero != end,
                (end - zero).isFinite, (0...6).contains(decimals), (0...last).contains(from ?? last),
                (prefix ?? "").count <= 32, (suffix ?? "").count <= 32, (1...128).contains(rows.count)
            else {
                throw ModelError.invalid(
                    "bars need distinct axis endpoints, positive maximum, decimals 0…6, a valid start and 1…128 rows")
            }
            let positions = scene.nodes.indicesByID
            var seen = Set<String>()
            return try rows.map { row in
                guard (0...maximum).contains(row.value), seen.insert(row.bar).inserted, seen.insert(row.label).inserted,
                    let bar = positions[row.bar], scene.nodes[bar].type == "shape",
                    let label = positions[row.label], scene.nodes[label].type == "text",
                    Double(String(format: "%.\(decimals)f", row.value)) == row.value
                else {
                    throw ModelError.invalid(
                        "\(row.bar) needs unique shape and text ids and an in-range value exact at \(decimals) decimals"
                    )
                }
                return (row, bar, label)
            }
        }
    }

    mutating func checkBars(
        _ scale: BarScale, nodes: [EvalNode], boxes: [String: CGRect], frame: Int, evaluator: Evaluator
    ) {
        let byID = Dictionary(uniqueKeysWithValues: nodes.map { ($0.node.id, $0) })
        let masks = Set(nodes.compactMap { $0.props["mask"]?["node"]?.string })
        let vertical = scale.vertical == true
        for row in scale.rows {
            let key = "bar \(row.bar)"
            let target = scale.display(row)
            if let label = byID[row.label], boxes[row.label] != nil,
                (label.color("color") ?? label.color("fill"))?.a != 0
            {
                let input = TextLayoutInput(label, evaluator: evaluator)
                let actual = input.runs?.map(\.text).joined() ?? input.text
                if actual != target {
                    record("\(key) label", frame, "\(row.label) reads '\(actual.prefix(80))', expected '\(target)'")
                }
            } else {
                record("\(key) label", frame, "missing \(row.label)")
            }
            guard let bar = byID[row.bar], bar.opacity > 0.0001, !bar.is3D, bar.str("shape", "rect") == "rect",
                !masks.contains(row.bar), bar.props["mask"] == nil, bar.props["effects"] == nil,
                bar.color("fill")?.a != 0,
                abs(bar.world[0].y) < 0.00001, abs(bar.world[1].x) < 0.00001,
                let r = SceneCritic.screenBounds(bar, evaluator: evaluator), (vertical ? r.width : r.height) > 0,
                row.value == 0 || !r.isEmpty
            else {
                record(key, frame, "expected a visible axis-aligned rectangle")
                continue
            }
            let lo = vertical ? r.minY : r.minX
            let hi = vertical ? r.maxY : r.maxX
            let (base, tip) = scale.end > scale.zero ? (lo, hi) : (hi, lo)
            let expected = scale.zero + scale.length(row)
            let error = max(abs(base - scale.zero), abs(tip - expected))
            if error > 1 {
                record(
                    key, frame,
                    "edges \(Self.px(base))→\(Self.px(tip))px, expected \(Self.px(scale.zero))→\(Self.px(expected))px for \(target)",
                    amount: error)
            }
        }
    }
}
