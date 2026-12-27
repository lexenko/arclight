import Foundation
import simd

/// Generate self-contained geometry for the ordinary model layer. No external
/// references, material files or executable directives pass through this writer.
extension AssetWriter {
    package static func writeSolid(
        _ kind: String, dimensions: [Double], bevel: Double?, name: String, to store: ProjectStore
    ) throws -> String {
        guard dimensions.count == 3, dimensions.allSatisfy({ (0.01...100_000).contains($0) }) else {
            throw Failure.bad("Use dimensions [width,height,depth] with each size in 0.01…100000.")
        }
        var mesh = SolidMesh()
        let half = SIMD3<Float>(dimensions.map { Float($0 / 2) })
        if kind == "roundedBox" {
            let b = Float(bevel ?? Double(half.min()) * 0.14)
            guard b >= half.max().ulp * 8, b < half.min() else {
                throw Failure.bad("The bevel must be positive and less than half the smallest dimension.")
            }
            mesh.box(half, radius: b)
        } else {
            guard bevel == nil else { throw Failure.bad("Use bevel only with roundedBox.") }
            switch kind {
            case "sphere": mesh.sphere(half)
            case "cylinder": mesh.cylinder(half)
            default: throw Failure.bad("Choose sphere, cylinder or roundedBox.")
            }
        }
        return try mesh.save(name, to: store)
    }

    /// Only numeric vertices and positive triangle indices. Re-encode from parsed
    /// values so an inline sketch can never ask Model I/O to open a sidecar file.
    package static func writeTriangles(_ data: Data, name: String, to store: ProjectStore) throws -> String {
        let invalid = Failure.bad(
            "Inline OBJ accepts v x y z and f i j k triangles only. Use asset_import for a model file.")
        guard data.count <= AssetSource.maxInlineBytes, let text = String(data: data, encoding: .utf8)
        else { throw invalid }
        var points = [SIMD3<Float>]()
        var mesh = SolidMesh()
        for line in text.split(whereSeparator: \.isNewline) {
            let columns = line.split(maxSplits: 4, whereSeparator: \.isWhitespace)
            guard let first = columns.first, !first.hasPrefix("#") else { continue }
            guard columns.count == 4 else { throw invalid }
            let values = columns.dropFirst()
            switch first {
            case "v":
                let p = values.compactMap { Float($0) }
                guard p.count == 3, p.allSatisfy({ abs($0) <= 100_000 }), points.count < 32_768 else { throw invalid }
                points.append(SIMD3(p))
            case "f":
                let indices = values.compactMap { Int($0) }
                guard indices.count == 3, indices.allSatisfy({ $0 >= 1 && $0 <= points.count }),
                    mesh.faces.count < 16_384
                else { throw invalid }
                let v = indices.map { points[$0 - 1] }
                let cross = simd_cross(v[1] - v[0], v[2] - v[0])
                guard simd_length_squared(cross) > 1e-16 else { throw invalid }
                let normal = simd_normalize(cross)
                let ids = v.map { mesh.append($0, normal) }
                mesh.triangle(ids[0], ids[1], ids[2])
            default: throw invalid
            }
        }
        guard !mesh.faces.isEmpty else { throw invalid }
        return try mesh.save(name, to: store)
    }
}

private struct SolidMesh {
    typealias Point = SIMD3<Float>
    var vertices: [(p: Point, n: Point)] = []
    var faces: [(Int, Int, Int)] = []

    @discardableResult
    mutating func append(_ p: Point, _ n: Point) -> Int {
        vertices.append((p, n))
        return vertices.count - 1
    }

    mutating func triangle(_ a: Int, _ b: Int, _ c: Int) {
        let v = vertices[a]
        let normal = simd_cross(vertices[b].p - v.p, vertices[c].p - v.p)
        let direction = simd_dot(normal, v.n)
        if direction > 0 { faces.append((a, b, c)) }
        if direction < 0 { faces.append((a, c, b)) }
    }

    private mutating func grid(width: Int, height: Int, vertex: (Int, Int) -> (Point, Point)) {
        let stride = width + 1
        for j in 0...height {
            for i in 0...width {
                let (p, n) = vertex(i, j)
                let a = append(p, n)
                guard j > 0, i > 0 else { continue }
                triangle(a - stride - 1, a - stride, a)
                triangle(a - stride - 1, a, a - 1)
            }
        }
    }

    mutating func box(_ half: Point, radius: Float) {
        let inner = half - Point(repeating: radius)
        // Snap each face's border grid onto the same rounded edges and corners.
        func axis(_ value: Float) -> [Float] {
            let side = (0...5).map { value + Float($0) * radius / 5 }
            return side.reversed().map { -$0 } + side
        }
        for k in 0...2 {
            let u = (k + 1) % 3, v = (k + 2) % 3
            let xs = axis(inner[u]), ys = axis(inner[v])
            for sign: Float in [-1, 1] {
                grid(width: xs.count - 1, height: ys.count - 1) { i, j in
                    var p = Point.zero
                    p[k] = half[k] * sign
                    p[u] = xs[i]
                    p[v] = ys[j]
                    let closest = simd_clamp(p, -inner, inner)
                    let normal = simd_normalize(p - closest)
                    return (closest + radius * normal, normal)
                }
            }
        }
    }

    mutating func sphere(_ half: Point) {
        grid(width: 64, height: 32) { i, j in
            let longitude = Float(i % 64) * .pi / 32
            let latitude = Float(j - 16) * .pi / 32
            let r: Float = j == 0 || j == 32 ? 0 : cos(latitude)
            let unit = Point(r * cos(longitude), sin(latitude), r * sin(longitude))
            return (unit * half, simd_normalize(unit / half))
        }
    }

    mutating func cylinder(_ half: Point) {
        func radial(_ i: Int) -> Point {
            let angle = Float(i % 64) * .pi / 32
            return Point(cos(angle), 0, sin(angle))
        }
        grid(width: 64, height: 1) { i, j in
            let r = radial(i)
            return ((r + Point(0, j == 0 ? -1 : 1, 0)) * half, simd_normalize(r / half))
        }
        for sign: Float in [-1, 1] {
            let n = Point(0, sign, 0)
            let center = append(n * half, n)
            for i in 0...64 {
                let v = append((n + radial(i)) * half, n)
                if i > 0 { triangle(center, v - 1, v) }
            }
        }
    }

    func save(_ name: String, to store: ProjectStore) throws -> String {
        var text = ""
        for v in vertices { text += "v \(v.p.x) \(v.p.y) \(v.p.z)\n" }
        for v in vertices { text += "vn \(v.n.x) \(v.n.y) \(v.n.z)\n" }
        for (i, j, k) in faces {
            text += "f \(i+1)//\(i+1) \(j+1)//\(j+1) \(k+1)//\(k+1)\n"
        }
        let base = (try SafeName.fileName(name) as NSString).deletingPathExtension
        return try store.createAsset(Data(text.utf8), name: base + ".obj")
    }
}
