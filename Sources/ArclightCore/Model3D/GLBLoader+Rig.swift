import Foundation
import simd

extension GLB {
    static func rig(
        g: JSONValue, pieces: [Rig.Piece], skins: [JSONValue], animations: [JSONValue],
        floats: (Int) throws -> (values: [Float], comps: Int), matrix: (JSONValue) -> simd_float4x4
    ) throws -> Rig {
        let rawNodes = g["nodes"]?.array ?? []
        let meshes = g["meshes"]?.array ?? []
        var rig = Rig()
        rig.nodes = buildRigNodes(rawNodes, meshes: meshes, pieces: pieces, matrix: matrix)
        rig.skins = try buildRigSkins(skins, floats: floats)
        rig.pieces = pieces
        rig.clips = try buildRigClips(animations, nodeCount: rig.nodes.count, floats: floats)
        return rig
    }

    private static func buildRigNodes(
        _ nodes: [JSONValue], meshes: [JSONValue], pieces: [Rig.Piece],
        matrix: (JSONValue) -> simd_float4x4
    ) -> [Rig.Node] {
        var out: [Rig.Node] = nodes.map { n in
            var r = Rig.Node()
            if let m = n["matrix"]?.doubles, m.count == 16 { r.matrix = matrix(n) }
            if let t = n["translation"]?.doubles, t.count == 3 { r.t = SIMD3(Float(t[0]), Float(t[1]), Float(t[2])) }
            if let q = n["rotation"]?.doubles, q.count == 4 {
                r.r = simd_quatf(ix: Float(q[0]), iy: Float(q[1]), iz: Float(q[2]), r: Float(q[3]))
            }
            if let s = n["scale"]?.doubles, s.count == 3 { r.s = SIMD3(Float(s[0]), Float(s[1]), Float(s[2])) }
            let mw = safeInt(n["mesh"]).flatMap { meshes.indices.contains($0) ? meshes[$0] : nil }
            r.weights = (n["weights"]?.doubles ?? mw?["weights"]?.doubles ?? []).map(Float.init)
            return r
        }
        for (i, n) in nodes.enumerated() {
            for c in n["children"]?.array ?? [] {
                if let ci = safeInt(c), ci >= 0, ci < out.count, ci != i { out[ci].parent = i }
            }
        }
        for p in pieces where p.node >= 0 && p.node < out.count && out[p.node].weights.count < p.targets.count {
            out[p.node].weights += [Float](repeating: 0, count: p.targets.count - out[p.node].weights.count)
        }
        return out
    }

    private static func buildRigSkins(
        _ skins: [JSONValue], floats: (Int) throws -> (values: [Float], comps: Int)
    ) throws -> [Rig.Skin] {
        try skins.map { s in
            let joints = (s["joints"]?.array ?? []).compactMap(safeInt)
            var inv: [simd_float4x4] = []
            if let a = safeInt(s["inverseBindMatrices"]) {
                let f = try floats(a)
                if f.comps == 16, f.values.count >= 16 {
                    inv = stride(from: 0, to: f.values.count - 15, by: 16).map { o in
                        simd_float4x4(
                            columns: (
                                SIMD4(f.values[o], f.values[o + 1], f.values[o + 2], f.values[o + 3]),
                                SIMD4(f.values[o + 4], f.values[o + 5], f.values[o + 6], f.values[o + 7]),
                                SIMD4(f.values[o + 8], f.values[o + 9], f.values[o + 10], f.values[o + 11]),
                                SIMD4(f.values[o + 12], f.values[o + 13], f.values[o + 14], f.values[o + 15])
                            ))
                    }
                }
            }
            return Rig.Skin(joints: joints, inverseBind: inv)
        }
    }

    private static func buildRigClips(
        _ animations: [JSONValue], nodeCount: Int,
        floats: (Int) throws -> (values: [Float], comps: Int)
    ) throws -> [Rig.Clip] {
        var clips: [Rig.Clip] = []
        for (ai, a) in animations.enumerated() {
            let samplers = a["samplers"]?.array ?? []
            var channels: [Rig.Channel] = []
            var duration: Float = 0
            for c in a["channels"]?.array ?? [] {
                guard let node = safeInt(c["target"]?["node"]), node >= 0, node < nodeCount,
                    let si = safeInt(c["sampler"]), samplers.indices.contains(si),
                    let inA = safeInt(samplers[si]["input"]), let outA = safeInt(samplers[si]["output"])
                else { continue }
                let path: Rig.Path
                switch c["target"]?["path"]?.string {
                case "translation": path = .translation
                case "rotation": path = .rotation
                case "scale": path = .scale
                case "weights": path = .weights
                default: continue
                }
                let interp: Rig.Interpolation =
                    ["STEP": .step, "CUBICSPLINE": .cubic][samplers[si]["interpolation"]?.string ?? ""] ?? .linear
                let times = try floats(Int(inA)).values
                let out = try floats(Int(outA))
                guard !times.isEmpty else { continue }
                let perKey = out.values.count / max(times.count * (interp == .cubic ? 3 : 1), 1)
                let comps = path == .weights ? perKey : out.comps
                guard comps > 0 else { continue }
                channels.append(
                    Rig.Channel(
                        node: node, path: path, times: times, values: out.values, comps: comps, interpolation: interp))
                duration = max(duration, times.last ?? 0)
            }
            let name = a["name"]?.string.flatMap { $0.isEmpty ? nil : $0 } ?? "clip \(ai)"
            clips.append(Rig.Clip(name: name, channels: channels, duration: duration))
        }
        return clips
    }
}
