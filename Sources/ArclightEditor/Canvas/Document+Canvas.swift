import AppKit
import ArclightCore
import CoreText
import Foundation
import simd

extension EvalNode {
    var anchor: CGPoint {
        let a = props["anchor"]?.doubles ?? [0, 0]
        return CGPoint(x: a.first ?? 0, y: a.count > 1 ? a[1] : 0)
    }
}

extension EditorDocument {

    func canvasQuad(_ n: EvalNode) -> [CGPoint]? {
        guard !n.is3D, let b = renderer.localBounds(n) else { return nil }
        return b.corners.map { p in
            let w = n.world * SIMD4<Float>(Float(p.x), Float(p.y), 0, 1)
            return CGPoint(x: CGFloat(w.x), y: CGFloat(w.y))
        }
    }

    func canvasRect(_ n: EvalNode) -> CGRect? { canvasQuad(n).map(TransformMath.bounds) }

    func isFullFrame(_ n: EvalNode) -> Bool {
        guard let b = renderer.localBounds(n) else { return false }
        let s = CGFloat(M.maxScale(n.world))
        return b.width * b.height * s * s >= canvasSize.width * canvasSize.height * 0.9
    }

    func pivot(_ n: EvalNode) -> CGPoint {
        let a = n.anchor
        let w = n.world * SIMD4<Float>(Float(a.x), Float(a.y), 0, 1)
        return CGPoint(x: CGFloat(w.x), y: CGFloat(w.y))
    }

    private func parentInverse(_ n: EvalNode, in nodes: [EvalNode]) -> simd_float4x4 {
        n.node.parent.flatMap { pid in nodes.first { $0.node.id == pid }?.world.inverse } ?? matrix_identity_float4x4
    }

    private var topLevelSelectedIds: Set<String> {
        Set(LayerTree.topLevel(scene, selectedIds))
    }

    private func unlockedSelection(in nodes: [EvalNode]) -> [EvalNode] {
        let ids = topLevelSelectedIds
        guard !ids.isEmpty else { return [] }
        if ids.count == 1, let id = ids.first {
            return isLocked(id) ? [] : nodes.filter { $0.node.id == id }
        }
        let locks = LayerLocks(scene)
        return nodes.filter { ids.contains($0.node.id) && !locks.contains($0.node.id) }
    }

    func movable2D(_ nodes: [EvalNode]) -> [EvalNode] {
        unlockedSelection(in: nodes).filter { !$0.is3D && renderer.localBounds($0) != nil }
    }

    var selected3D: String? {
        guard selectedIds.count == 1, let id = selection, let n = scene.node(id),
            Schema.always3D.contains(n.type), !isLocked(id)
        else { return nil }
        return id
    }

    var canOrbitCamera: Bool {
        guard let id = selection else { return true }
        if id == "@camera" { return true }
        guard let n = scene.node(id) else { return true }
        return Schema.always3D.contains(n.type) || n.props["3d"] == .value(true)
    }

    private var canvasFocused: Bool { CanvasFocus.doc == ObjectIdentifier(self) }

    func setProps(_ changes: [(id: String, prop: String, value: JSONValue)]) {
        guard !changes.isEmpty else { return }
        edit { s in
            for c in changes {
                let local = time - (s.node(c.id)?.start ?? 0)
                SceneOps.setProp(&s, id: c.id, prop: c.prop, value: c.value, localTime: local)
            }
        }
    }

    func offsetLayers(_ moves: [(node: EvalNode, by: CGSize)], in nodes: [EvalNode]) {
        var ch: [(id: String, prop: String, value: JSONValue)] = []
        for (n, d) in moves where d != .zero { ch += positionChanges(n, by: d, in: nodes) }
        setProps(ch)
    }

    func positionChanges(
        _ n: EvalNode, by d: CGSize, in nodes: [EvalNode]
    ) -> [(id: String, prop: String, value: JSONValue)] {
        let l = parentInverse(n, in: nodes) * SIMD4<Float>(Float(d.width), Float(d.height), 0, 0)
        return [
            (n.node.id, "x", .number((n.num("x", 0) + Double(l.x)).rounded())),
            (n.node.id, "y", .number((n.num("y", 0) + Double(l.y)).rounded())),
        ]
    }

    func toggleCanvasSelection(_ id: String) {
        let r = CanvasSelection.toggle(id, primary: selection, extras: multiSelection)
        multiSelection = r.extras
        selection = r.primary
    }

    @discardableResult
    func nudge(dx: Double, dy: Double) -> Bool {
        guard canvasFocused else { return false }
        let nodes = evaluate()
        let targets = unlockedSelection(in: nodes)
        guard !targets.isEmpty else { return false }
        offsetLayers(targets.map { ($0, CGSize(width: dx, height: dy)) }, in: nodes)
        return true
    }

    func align(_ mode: AlignMode) {
        let nodes = evaluate()
        let items = movable2D(nodes).compactMap { n in canvasRect(n).map { (n, $0) } }
        guard !items.isEmpty, !(mode.isDistribute && items.count < 3) else { return }
        let bounds = items.count == 1 ? CGRect(origin: .zero, size: canvasSize) : nil
        let offs = Align.offsets(items.map(\.1), mode, to: bounds)
        offsetLayers(zip(items, offs).map { ($0.0, $1) }, in: nodes)
    }

    private func cameraState(at T: Double? = nil) -> CameraState {
        let t = T ?? time
        let cs = canvasSize
        renderer.evaluator.variant = project.activeVariant
        renderer.evaluator.theme = scene.theme(over: project.theme)
        return CameraState.make(
            renderer.evaluator.sceneValue(scene.camera, scene, T: t),
            width: Float(cs.width), height: Float(cs.height), time: t)
    }

    func cameraEyeTarget() -> (eye: SIMD3<Float>, target: SIMD3<Float>) {
        renderer.evaluator.variant = project.activeVariant
        renderer.evaluator.theme = scene.theme(over: project.theme)
        let v = renderer.evaluator.sceneValue(scene.camera, scene, T: time)
        return Space3D.eyeTarget(v, width: Float(canvasSize.width), height: Float(canvasSize.height))
    }

    func setCamera(eye: SIMD3<Float>, target: SIMD3<Float>) {
        let t = time
        edit { s in
            var p = s.camera ?? .value(.object([:]))
            if case .value(let v) = p, v.object == nil { p = .value(.object([:])) }
            let hasTarget = (p.rawValue(at: t)?.object?["target"]) != nil
            p = p.setting(path: ["position"], to: Space3D.json(eye), at: t) ?? p
            if !hasTarget { p = p.setting(path: ["target"], to: Space3D.json(target), at: t) ?? p }
            s.camera = p
        }
    }

    func dollyCamera(factor: Float) {
        let (eye, target) = cameraEyeTarget()
        setCamera(eye: Space3D.dolly(eye: eye, target: target, factor: factor), target: target)
    }

    func project(_ p: SIMD3<Float>) -> CGPoint? {
        let c = cameraState().viewProj * SIMD4<Float>(p, 1)
        guard c.w > 1e-4 else { return nil }
        let cs = canvasSize
        return CGPoint(x: CGFloat((c.x / c.w + 1) / 2) * cs.width, y: CGFloat((1 - c.y / c.w) / 2) * cs.height)
    }

    func floorPoint(_ c: CGPoint, planeY: Float) -> SIMD3<Float>? {
        let r = cameraState().ray(
            at: SIMD2(Float(c.x), Float(c.y)), width: Float(canvasSize.width), height: Float(canvasSize.height))
        return Space3D.hitPlane(origin: r.origin, dir: r.dir, planeY: planeY)
    }

    func dropFiles(_ urls: [URL], at c: CGPoint) {
        if urls.count == 1, let source = urls.first, MovieAsset.supports(source), !isThumbnail {
            importMovie(source, includeAudio: true)
            return
        }
        var notes: [String] = []
        var audio: [String] = []
        var k = 0
        for u in urls {
            do {
                switch DropKind.of(u) {
                case .image:
                    let name = try importIfNeeded(u)
                    var props: [String: JSONValue] = [
                        "src": .string(name), "x": .number((c.x + CGFloat(k * 24)).rounded()),
                        "y": .number((c.y + CGFloat(k * 24)).rounded()),
                    ]
                    if let w = fittedWidth(u) { props["width"] = .number(w) }
                    addNode("image", props: props)
                    k += 1
                    notes.append(name)
                case .model:
                    let name = try importIfNeeded(u)
                    addNode(
                        "model",
                        props: [
                            "src": .string(name), "x": .number((c.x + CGFloat(k * 24)).rounded()),
                            "y": .number((c.y + CGFloat(k * 24)).rounded()), "z": 0, "size": 500, "material": "clay",
                        ], idBase: "model")
                    k += 1
                    notes.append(name)
                case .audio:
                    audio.append(try importIfNeeded(u))
                case .font:
                    let (_, dest) = try LibraryModel.importFile(u, into: url)
                    let family = Self.fontFamily(dest).map { " (\($0))" } ?? ""
                    notes.append("font \(dest.lastPathComponent)\(family)")
                case .svg:
                    notes.append("SVG not supported yet (\(u.lastPathComponent))")
                case .unsupported:
                    notes.append("can't import \(u.lastPathComponent)")
                }
            } catch {
                notes.append("\(u.lastPathComponent): \(error.localizedDescription)")
            }
        }
        if !audio.isEmpty {
            if isThumbnail {
                notes.append("imported audio to library · " + audio.joined(separator: ", "))
            } else if scene.audio == nil, audio.count == 1 {
                edit { $0.audio = AudioRef(src: audio[0]) }
                notes.append("audio \(audio[0])")
            } else {
                let offset = (time * 1000).rounded() / 1000
                let ops: [JSONValue] = audio.map { ["op": "sound", "src": .string($0), "offset": .number(offset)] }
                do {
                    let result = try SceneOps.apply(ops, to: scene)
                    edit { $0 = result.scene }
                    notes.append("added at \(fmt(offset))s · " + audio.joined(separator: ", "))
                } catch { notes.append("audio imported, couldn't place clips: \(error)") }
            }
        }
        if !notes.isEmpty {
            libraryVersion += 1
            flash("Dropped · " + notes.joined(separator: ", "))
        }
    }

    private func importIfNeeded(_ u: URL) throws -> String {
        if u.deletingLastPathComponent().standardizedFileURL == assets.standardizedFileURL {
            return u.lastPathComponent
        }
        return try store.importAsset(from: u)
    }

    private func fittedWidth(_ u: URL) -> Double? {
        guard let rep = NSImageRep(contentsOf: u), rep.pixelsWide > 0, rep.pixelsHigh > 0 else { return nil }
        let w = Double(rep.pixelsWide), h = Double(rep.pixelsHigh)
        let k = min(Double(canvasSize.width) * 0.8 / w, Double(canvasSize.height) * 0.8 / h)
        return k < 1 ? (w * k).rounded() : nil
    }

    private static func fontFamily(_ u: URL) -> String? {
        guard let ds = CTFontManagerCreateFontDescriptorsFromURL(u as CFURL) as? [CTFontDescriptor], let d = ds.first
        else { return nil }
        return CTFontDescriptorCopyAttribute(d, kCTFontFamilyNameAttribute) as? String
    }
}
