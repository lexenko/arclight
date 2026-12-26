import ArclightCore
import CoreGraphics
import Foundation

extension MCPServer {
    func renderPixelInspection(
        _ a: [String: JSONValue], store s: ProjectStore, renderer r: Renderer
    ) throws
        -> [JSONValue]
    {
        let id: String
        if let scene = a["scene"]?.string, !scene.isEmpty {
            id = scene
        } else if let first = a["shots"]?.array?.first?.object?["scene"]?.string, !first.isEmpty {
            id = first
        } else {
            throw ToolError("region/focus needs a scene (or shots) to inspect")
        }
        let scene = try s.scene(id)
        let time: Double = a["time"]?.double ?? a["times"]?.doubles?.first ?? (0.15 * scene.duration).rounded(places: 2)
        let (cw, ch) = s.project.size(for: scene)
        let (area, what, detail) = try inspectionBounds(a, scene: scene, store: s, renderer: r, time: time)
        let rect = try inspectionCrop(area, width: cw, height: ch)
        let full = try r.image(scene: scene, project: s.project, assets: s.assetsURL, time: time, scale: 1)
        guard let crop = ImageData.crop(full, rect) else { throw ToolError("crop failed") }
        if let path = a["save"]?.string { try ImageFile.exportPNG(crop, to: outputURL(path, in: s)) }
        guard let png = ImageData.png(crop) else { throw ToolError("encode failed") }
        var note =
            "\(id) rev \(scene.rev) t=\(String(format: "%g", time)) \(what) "
            + "[\(Int(rect.minX)),\(Int(rect.minY)),\(Int(rect.width)),\(Int(rect.height))] "
            + "\(crop.width)x\(crop.height) native 1:1 PNG" + detail
        if a["region"] != nil, !scene.isDraft, scene.rev <= 3, !reviewedScenes.contains(scene.id) {
            note +=
                "\nHint: finish a complete playable cut and run review_cut (macro check) before polishing detail regions."
        }
        recordPreview(scene, times: [])
        return [
            ["type": "image", "data": .string(png.base64EncodedString()), "mimeType": "image/png"],
            ["type": "text", "text": .string(note)],
        ]
    }

    private func inspectionBounds(
        _ a: [String: JSONValue], scene: Scene, store s: ProjectStore, renderer r: Renderer, time: Double
    ) throws -> (CGRect, String, String) {
        if let region = a["region"]?.doubles {
            guard region.count == 4 else { throw ToolError("region must be [x, y, w, h]") }
            let (x, y, w, h) = (region[0], region[1], region[2], region[3])
            guard w.isFinite, h.isFinite, w > 0, h > 0 else { throw ToolError("region w and h must be above 0") }
            return (CGRect(x: x, y: y, width: w, height: h), "region", "")
        }
        let nodeId = try a.str("focus")
        guard scene.node(nodeId) != nil else { throw ToolError("no node '\(nodeId)' in scene \(scene.id)") }
        guard
            let bounds = ContactSheet.nodeBounds(
                scene, project: s.project, assets: s.assetsURL, node: nodeId, time: time, expr: r.evaluator.expr)
        else {
            throw ToolError(
                "node '\(nodeId)' has no measurable visible 2D bounds at t=\(String(format: "%g", time)) — check visibility or inspect region:[x,y,w,h]"
            )
        }
        let pad = max(8, (max(bounds.width, bounds.height) * 0.1).rounded())
        let padded = bounds.insetBy(dx: -pad, dy: -pad).integral
        let limit = CGFloat(ContactSheet.maxInspectionEdge)
        let width = min(padded.width, limit), height = min(padded.height, limit)
        let rect = CGRect(
            x: floor(padded.midX - width / 2), y: floor(padded.midY - height / 2), width: width, height: height)
        let centered = bounds.integral.width > limit || bounds.integral.height > limit
        let detail = centered ? " (center only, use region:[x,y,w,h] to inspect edges)" : ""
        return (rect, "focus:\(nodeId)", detail)
    }

    private func inspectionCrop(_ area: CGRect, width cw: Int, height ch: Int) throws -> CGRect {
        let canvas = CGRect(x: 0, y: 0, width: cw, height: ch)
        var rect = area.intersection(canvas)
        guard !rect.isNull, rect.width >= 1, rect.height >= 1 else {
            throw ToolError("crop is outside the \(cw)x\(ch) canvas")
        }
        // Bound the output while staying 1:1: clamp the crop's long edge, never resample.
        let long = max(rect.width, rect.height)
        if long > CGFloat(ContactSheet.maxInspectionEdge) {
            let k = CGFloat(ContactSheet.maxInspectionEdge) / long
            rect = CGRect(x: rect.minX, y: rect.minY, width: rect.width * k, height: rect.height * k)
        }
        return rect.integral
    }
}
