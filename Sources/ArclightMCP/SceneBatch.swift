import ArclightCore
import Foundation
import os

/// Cooperative cancellation for batch scene edits. Checked between per-scene commits;
/// scenes already saved are never rolled back, the rest are reported as cancelled.
/// `beforeCommit` is a seam for the host (or tests) to observe or cancel each commit.
enum SceneBatchControl {
    private struct State {
        var cancelled = false
        var beforeCommit: (@Sendable (String) -> Void)?
    }
    private static let lock = OSAllocatedUnfairLock(initialState: State())
    static var isCancelled: Bool { lock.withLock { $0.cancelled } }
    static func cancel() { lock.withLock { $0.cancelled = true } }
    static func reset() { lock.withLock { $0 = State() } }
    static var beforeCommit: (@Sendable (String) -> Void)? {
        get { lock.withLock { $0.beforeCommit } }
        set { lock.withLock { $0.beforeCommit = newValue } }
    }
}

enum SceneBatch {
    enum Detail: String { case tree, outline, full }
    enum Section: String { case nodes, sounds, meta }

    static func detail(_ a: [String: JSONValue]) throws -> Detail? {
        if let d = a["detail"] {
            guard let v = d.string.flatMap(Detail.init(rawValue:)) else {
                throw ToolError("detail must be tree, outline or full")
            }
            if a["full"] != nil { throw ToolError("use 'detail' or 'full', not both") }
            return v
        }
        if a["full"]?.bool == true { return .full }
        return nil
    }

    static func section(_ a: [String: JSONValue]) throws -> Section? {
        guard let s = a["section"] else { return nil }
        guard let v = s.string.flatMap(Section.init(rawValue:)) else {
            throw ToolError("section must be nodes, sounds or meta")
        }
        return v
    }

    static func resolve(_ a: [String: JSONValue], store s: ProjectStore) throws -> [String] {
        guard let arr = a["scenes"]?.array, !arr.isEmpty else {
            throw ToolError("scenes must be a non-empty array of ids or [\"*\"]")
        }
        let ids = try arr.map { v -> String in
            guard let id = v.string, !id.isEmpty else { throw ToolError("scenes entries must be id strings") }
            return id
        }
        if ids.contains("*") { return (s.orderedScenes + s.draftScenes).map(\.id) }
        var seen = Set<String>()
        return ids.filter { seen.insert($0).inserted }
    }

    // MARK: - Reads

    static func read(ids: [String], detail: Detail, section: Section?, store s: ProjectStore) -> String {
        var blocks: [String] = []
        var missing: [String] = []
        for id in ids {
            guard let sc = s.scenes[id] else { missing.append(id); continue }
            blocks.append(text(sc, detail: detail, section: section, project: s.project))
        }
        var out = blocks.isEmpty ? "no scenes matched" : blocks.joined(separator: "\n")
        if !missing.isEmpty { out += "\nnot found: " + missing.joined(separator: ", ") }
        return out
    }

    static func text(_ sc: Scene, detail: Detail, section: Section?, project: Project) -> String {
        if detail == .full { return compactJSON(slice(sc, section: section)) }
        let header =
            "scene \(sc.id) rev \(sc.rev) (\(sc.nodes.count) nodes, \(Format.number(sc.duration))s)"
            + (sc.isDraft ? " draft" : "")
        var lines = [header]
        switch section {
        case .nodes: lines += nodeLines(sc, detail: detail)
        case .sounds: lines += soundLines(sc, detail: detail)
        case .meta: lines += metaLines(sc, detail: detail, project: project)
        case nil:
            if detail == .tree {
                lines += nodeLines(sc, detail: detail)
            } else {
                lines += metaLines(sc, detail: detail, project: project)
                lines += soundLines(sc, detail: detail)
                lines += nodeLines(sc, detail: detail)
            }
        }
        return lines.joined(separator: "\n")
    }

    static func slice(_ sc: Scene, section: Section?) -> JSONValue {
        guard var o = try? JSONValue(encoding: sc).object else { return .object([:]) }
        switch section {
        case .nodes: o = o.filter { ["id", "rev", "nodes"].contains($0.key) }
        case .sounds:
            o = o.filter {
                ["id", "rev", "audio", "sounds", "loudness", "soundIntensity", "stemMix", "room"].contains($0.key)
            }
        case .meta:
            o = o.filter {
                !["nodes", "audio", "sounds", "loudness", "soundIntensity", "stemMix", "room"].contains($0.key)
            }
        case nil: break
        }
        return .object(o)
    }

    static func nodeLines(_ sc: Scene, detail: Detail) -> [String] {
        let ids = Set(sc.nodes.map(\.id))
        var children: [String: [Node]] = [:]
        for n in sc.nodes { children[n.parent.flatMap { ids.contains($0) ? $0 : nil } ?? "", default: []].append(n) }
        var out: [String] = []
        func walk(_ parent: String, _ depth: Int) {
            for n in children[parent] ?? [] {
                let indent = String(repeating: "  ", count: depth)
                if detail == .tree {
                    var line = "\(n.id) \(n.type)"
                    if let s = n.start ?? n.end.map({ _ in 0 }) {
                        line += " [\(Format.number(s))-\(n.end.map(Format.number) ?? "end")]"
                    }
                    out.append(indent + line)
                } else {
                    out.append(indent + Outline.node(n))
                }
                walk(n.id, depth + 1)
            }
        }
        walk("", 0)
        return out
    }

    static func soundLines(_ sc: Scene, detail: Detail) -> [String] {
        var out: [String] = []
        func extras(_ r: AudioRef) -> String {
            guard detail != .tree, var o = try? JSONValue(encoding: r).object else { return "" }
            for k in ["id", "src", "offset"] { o.removeValue(forKey: k) }
            if var phrase = o["phrase"]?.object, let notes = phrase.removeValue(forKey: "notes")?.array {
                if phrase["texture"] == nil { phrase["noteCount"] = .number(Double(notes.count)) }
                o["phrase"] = .object(phrase)
            }
            return o.isEmpty ? "" : " " + compactJSON(JSONValue.object(o))
        }
        if let a = sc.audio { out.append("audio: \(a.src)@\(Format.number(a.offset ?? 0))" + extras(a)) }
        if let room = sc.room, let value = try? JSONValue(encoding: room) {
            out.append("room: " + compactJSON(value))
        }
        if let level = sc.soundIntensity { out.append("soundIntensity: \(level.rawValue)") }
        if let mix = sc.stemMix, !mix.isEmpty {
            let parts = SoundStemRole.ordered.compactMap { r -> String? in
                guard let m = mix[r.rawValue], !m.isNeutral else { return nil }
                return "\(r.rawValue)=\(m.isMuted ? "muted" : AudioClip.dB(m.effectiveGain))"
            }
            if !parts.isEmpty { out.append("stemMix: \(parts.joined(separator: ", "))") }
        }
        if let l = sc.loudness { out.append("loudness: \(Format.number(l)) LUFS") }
        for r in sc.sounds ?? [] {
            out.append("sound \(r.id ?? "?")=\(r.src)@\(Format.number(r.offset ?? 0))" + extras(r))
        }
        return out
    }

    static func metaLines(_ sc: Scene, detail: Detail, project: Project) -> [String] {
        let (w, h) = project.size(for: sc)
        var head = "\(Format.number(sc.duration))s \(w)x\(h)@\(Format.number(sc.fps ?? project.fps))"
        if detail != .tree, let bg = sc.background { head += " bg=" + shortProp(bg) }
        var out = [head]
        if let ms = sc.markers, !ms.isEmpty {
            out.append("markers: " + ms.map { "\($0.name)@\(Format.number($0.t))" }.joined(separator: ", "))
        }
        guard detail != .tree else { return out }
        for (k, p) in [
            ("camera", sc.camera), ("fog", sc.fog), ("ambientSky", sc.ambientSky), ("ambientGround", sc.ambientGround),
            ("post", sc.post),
        ] {
            guard let p else { continue }
            out.append("\(k): " + (p.isAnimated ? "(animated, \(p.keyCount) keys) " : "") + compactJSON(p.json))
        }
        if let th = sc.theme, !th.isEmpty { out.append("theme: " + compactJSON(JSONValue.object(th))) }
        return out
    }

    static func shortProp(_ p: Prop) -> String {
        guard case .value(let v) = p else { return "~" }
        let s = compactJSON(v)
        return s.count > 48 ? String(s.prefix(45)) + "…" : s
    }

    // MARK: - Edits

    struct Prepared {
        var index: Int
        var id: String
        var rev: Int
        var result: SceneOps.Result
    }

    struct Failure {
        var index: Int
        var id: String
        var reason: String
    }

    static func prevalidate(
        _ edits: [JSONValue], store s: ProjectStore, expr: ExprEngine
    ) -> (prepared: [Prepared], failures: [Failure]) {
        var prepared: [Prepared] = []
        var failures: [Failure] = []
        for (i, e) in edits.enumerated() {
            guard let o = e.object else {
                failures.append(.init(index: i, id: "?", reason: "edit must be an object")); continue
            }
            guard let id = o["scene"]?.string, !id.isEmpty else {
                failures.append(.init(index: i, id: "?", reason: "needs 'scene'")); continue
            }
            guard let ops = o["ops"]?.array, !ops.isEmpty else {
                failures.append(.init(index: i, id: id, reason: "ops must be a non-empty array")); continue
            }
            guard let revD = o["rev"]?.double else {
                failures.append(.init(index: i, id: id, reason: "needs 'rev' (read scene_get first)")); continue
            }
            let rev: Int
            do { rev = try SafeNumber.int(revD, "rev", in: 0...SafeNumber.maxCount) } catch {
                failures.append(.init(index: i, id: id, reason: "\(error)")); continue
            }
            guard let scene = s.scenes[id] else {
                failures.append(.init(index: i, id: id, reason: "not found")); continue
            }
            guard scene.rev == rev else {
                failures.append(
                    .init(index: i, id: id, reason: "stale rev (want \(rev), now \(scene.rev)) — re-read and retry"))
                continue
            }
            do {
                let r = try SceneOps.apply(ops, to: scene)
                let issues = Validator.validate(r.scene, expr: expr)
                if !issues.isEmpty {
                    failures.append(
                        .init(
                            index: i, id: id,
                            reason: "not saved — fix:\n" + issues.map { "  - \($0)" }.joined(separator: "\n")))
                    continue
                }
                prepared.append(.init(index: i, id: id, rev: rev, result: r))
            } catch {
                failures.append(.init(index: i, id: id, reason: "\(error)"))
            }
        }
        return (prepared, failures)
    }

    static func report(
        saved: [(id: String, scene: Scene, changed: [String])], failures: [Failure],
        cancelled: [Failure], total: Int, strict: Bool, store s: ProjectStore, expr: ExprEngine
    ) -> String {
        var lines = [
            "batch: \(saved.count) saved, \(failures.count) failed, \(cancelled.count) cancelled (of \(total))"
                + (strict && !failures.isEmpty ? " — strict: nothing saved" : "")
        ]
        for entry in saved {
            let sc = entry.scene
            lines.append(
                "saved \(sc.id) rev \(sc.rev) (\(sc.nodes.count) nodes, \(Format.number(sc.duration))s)")
            let shown = entry.changed.prefix(6).compactMap { sc.node($0) }
            lines += shown.map { "  " + Outline.node($0) }
            if entry.changed.count > shown.count { lines.append("  … \(entry.changed.count - shown.count) more") }
            let issues = SceneCritic.analyze(sc, project: s.project, expr: expr, assets: s.assetsURL)
            let errors = issues.filter { $0.severity == .error }
            for issue in errors.prefix(4) { lines.append("  " + issue.line) }
            for warning in issues.filter({ $0.severity == .warning }).prefix(2) { lines.append("  " + warning.line) }
            if errors.count > 4 { lines.append("  … \(errors.count - 4) more errors") }
        }
        for f in failures { lines.append("failed \(f.id): \(f.reason)") }
        for c in cancelled { lines.append("cancelled \(c.id) (not applied)") }
        return lines.joined(separator: "\n")
    }
}
