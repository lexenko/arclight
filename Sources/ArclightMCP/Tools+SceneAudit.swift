import ArclightCore
import Foundation

extension MCPServer {
    private func batchScenes(_ list: [String], store s: ProjectStore) throws -> [Scene] {
        let ids = list.contains("*") ? s.orderedScenes.map(\.id) : list
        guard !ids.isEmpty else { throw ToolError("no scenes to check") }
        var seen = Set<String>()
        return try ids.filter { seen.insert($0).inserted }.map { try s.scene($0) }
    }

    private struct SceneCheck {
        var scene: Scene
        var missing: [String]
        var report: MixReport?
    }

    private func checkScenes(
        _ scenes: [Scene], store s: ProjectStore, arguments: [String: JSONValue]? = nil
    ) throws -> [SceneCheck] {
        // Validate every range before decoding any audio.
        let windows = try scenes.map { scene in
            try arguments.map { try MixWindow(scene: scene, arguments: $0, batch: true) }
        }
        return zip(scenes, windows).map { scene, window in
            let rendered = SceneMix.render(scene, assets: s.assetsURL)
            let report: MixReport?
            if rendered.stems.isEmpty {
                report = nil
            } else if let window {
                report = window.report(scene, rendered: rendered)
            } else {
                report = MixReport.make(scene, rendered: rendered)
            }
            return SceneCheck(scene: scene, missing: rendered.missing, report: report)
        }
    }

    private func acrossScenes(_ scenes: [Scene], store: ProjectStore) -> String? {
        let notes = SoundAudit.crossScene(scenes, assets: store.assetsURL)
        guard !notes.isEmpty else { return nil }
        return "across scenes:\n" + notes.map { "  ! " + $0 }.joined(separator: "\n")
    }

    func mixCheckBatch(
        _ list: [String], a: [String: JSONValue], store s: ProjectStore
    ) throws -> [JSONValue] {
        let scenes = try batchScenes(list, store: s)
        let checks = try checkScenes(scenes, store: s, arguments: a)
        let full = a["full"]?.bool == true
        var lines: [String] = []
        var clean: [String] = []
        var failed = 0
        for c in checks {
            guard let report = c.report else {
                if c.missing.isEmpty {
                    clean.append(c.scene.id)
                } else {
                    failed += 1
                    lines.append(
                        "\(c.scene.id): ! files not found: \(c.missing.joined(separator: ", "))")
                }
                continue
            }
            if report.warnings.isEmpty {
                clean.append(c.scene.id)
                if !full { continue }
            } else {
                failed += 1
            }
            let detail = full ? report.text : report.warnings.map { "  ! " + $0 }.joined(separator: "\n")
            lines.append("\(c.scene.id) rev \(c.scene.rev):\n" + detail)
        }
        var out = ["mix_check \(checks.count) scenes — \(failed) with problems, \(clean.count) clean"]
        out += lines
        if !clean.isEmpty { out.append("clean: " + clean.joined(separator: ", ")) }
        if let cross = acrossScenes(scenes, store: s) { out.append(cross) }
        return text(out.joined(separator: "\n"))
    }

    func audioAuditTool() -> Tool {
        Tool(
            name: "audio_audit",
            description:
                "Compact deterministic audit of sound across scenes: cue fit (level vs voice, speech overlap, ducking, event markers), repeated cues and endings, extreme pitch/rate, clipping. Measurements only — it cannot listen; confirm taste by ear (ask_choice stage \"sound\"). Defaults to all scenes.",
            schema: schema(
                [
                    "scene": prop("string", "One scene"),
                    "scenes": prop("array", "Scene ids or [\"*\"]", extra: ["items": ["type": "string"]]),
                ]),
            readOnly: true
        ) { [unowned self] a in
            let s = try requireStore()
            let scenes: [Scene]
            if let list = a["scenes"]?.array?.compactMap(\.string) {
                scenes = try batchScenes(list, store: s)
            } else if let sid = a["scene"]?.string {
                scenes = [try s.scene(sid)]
            } else {
                scenes = s.orderedScenes
            }
            guard !scenes.isEmpty else { return text("audio_audit: no scenes") }
            let checks = try checkScenes(scenes, store: s)
            var lines = [
                "audio_audit \(scenes.count) scenes — deterministic measurements, not a listening pass; confirm taste by ear"
            ]
            var clean: [String] = []
            var failed = 0
            for c in checks {
                var warnings = c.report?.warnings ?? []
                if c.report == nil {
                    warnings += c.missing.map { "'\($0)' not found in assets/ — it is silent" }
                }
                let advice = c.report.map { SoundAudit.cueNotes(c.scene, report: $0) } ?? []
                if warnings.isEmpty { clean.append(c.scene.id) } else { failed += 1 }
                if warnings.isEmpty && advice.isEmpty { continue }
                var block = "\(c.scene.id) rev \(c.scene.rev):"
                block += warnings.map { "\n  ! " + $0 }.joined()
                block += advice.map { "\n  ? " + $0 }.joined()
                lines.append(block)
            }
            let cross = acrossScenes(scenes, store: s)
            if let cross { lines.append(cross) }
            if !clean.isEmpty { lines.append("clean: " + clean.joined(separator: ", ")) }
            if failed == 0 && cross == nil { lines.append("no problems measured") }
            return text(lines.joined(separator: "\n"))
        }
    }
}
