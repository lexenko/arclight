import ArclightCore
import ArclightPrompts
import Foundation

extension MCPServer {
    func soundSearchTool() -> Tool {
        Tool(
            name: "sound_search",
            description:
                "Find recordings by action or material. Query instruments with source local for editable sound_phrase voices and ranges. An empty query lists local Foley and motion recordings with contact times and family counts. Auto tries local before Openverse (remote query). Use kind music with empty query for included instrumental tracks. For gesture banks keys/trace use sound_fit or audio_listen take.",
            schema: schema(
                [
                    "query": prop("string", "English keywords or empty for offline catalog"),
                    "source": prop("string", nil, extra: ["enum": ["auto", "local", "online"]]),
                    "kind": prop("string", nil, extra: ["enum": ["sfx", "music", "any"]]),
                    "max_seconds": prop("number"),
                    "min_seconds": prop("number"),
                    "limit": prop("integer", "1–100 (default 100 for an empty query, 12 otherwise)"),
                    "any_license": prop("boolean", "Include NC/ND"),
                    "measure": prop("boolean", "Measure top 5"),
                ], required: ["query"]),
            readOnly: true
        ) { [unowned self] a in
            let q = a["query"]?.string?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            guard let source = SoundLibrary.Source(rawValue: a["source"]?.string ?? "auto") else {
                throw ToolError("Invalid sound source")
            }
            let kind = SoundLibrary.Kind(rawValue: a["kind"]?.string ?? "any") ?? .any
            let limit = try SafeNumber.int(a["limit"]?.double ?? (q.isEmpty ? 100 : 12), "limit", in: 1...100)
            if source != .online, kind == .any, a["min_seconds"] == nil, a["max_seconds"] == nil,
                a["measure"]?.bool != true, let voices = SoundLibrary.editableVoices(for: q)
            {
                return text(
                    "Editable sound_phrase voices. Use role:\"music\" for score parts.\n" + voices
                )
            }
            let lib = soundLibrary
            let maxS = a["max_seconds"]?.double, minS = a["min_seconds"]?.double
            let commercial = a["any_license"]?.bool != true
            let items = try blocking {
                try await lib.search(
                    q, kind: kind, limit: limit, minSeconds: minS, maxSeconds: maxS, commercial: commercial,
                    source: source)
            }
            guard !items.isEmpty else {
                return text(Self.noSoundMatch(q, source: source, kind: kind))
            }
            if q.isEmpty, kind != .music, a["measure"]?.bool != true {
                var out = items.map { item in
                    let point = item.contact.map { ", contact +\(Format.number($0))s" } ?? ""
                    return "\(item.id) (\(Format.number(item.duration ?? 0))s\(point)) \(item.title)"
                }.joined(separator: "\n")
                let counts = SoundLibrary.familyCounts(items)
                if !counts.isEmpty {
                    out +=
                        "\nLocal summary: \(items.count) item(s) — "
                        + counts.map { "\($0.family) \($0.count)" }.joined(separator: " · ") + "."
                }
                out += "\n" + SoundLibrary.gestureHintText
                out +=
                    "\nLocal recordings (motion-: included, foley-: CC0). sound_import takes at (start) or contact_at (marked contact)."
                return text(out)
            }
            var measures: [String: String] = [:]
            if a["measure"]?.bool == true {
                for item in items.prefix(5) {
                    if let d = try? blocking({ try await lib.measure(item) }) { measures[item.id] = d.line }
                }
            }
            var notes: [String] = []
            if let group = SoundLibrary.proxyGroups(for: q).first, items.count <= 2, source != .online {
                notes.append(
                    "limited local palette — \(group.summary). Honest proxies (approximations, not exact matches): "
                        + group.proxies.map { "\($0.id) (\($0.note))" }.joined(separator: "; ") + ".")
            }
            if let hint = SoundLibrary.gestureHint(for: q, items: items) { notes.append(hint) }
            notes.append(
                "sound_import {sound: id, scene, at} to use one (free; credits go to assets/CREDITS.md).")
            let tail = "\n" + notes.joined(separator: "\n")
            return text(
                items.map { $0.line + (measures[$0.id].map { "\n    measured: " + $0 } ?? "") }.joined(
                    separator: "\n") + tail)
        }
    }

    private static func noSoundMatch(_ q: String, source: SoundLibrary.Source, kind: SoundLibrary.Kind) -> String {
        var lines: [String] = []
        if source == .online {
            lines.append("no online match for “\(q)”.")
        } else if kind == .music {
            lines.append("no bundled local music match for “\(q)”.")
        } else {
            lines.append("no local match for “\(q)” in the bundled recordings.")
        }
        let banks = SoundLibrary.gestureBankMatches(for: q)
        for bank in banks {
            lines.append(
                "bundled gesture bank (not listed by sound_search): \(bank.id) — \(bank.title). Use \(bank.usage).")
        }
        for group in SoundLibrary.proxyGroups(for: q).prefix(2) {
            lines.append("\(group.summary):")
            for proxy in group.proxies {
                lines.append("  honest proxy, not a match — \(proxy.id): \(proxy.note)")
            }
            if let hint = group.offlineHint { lines.append("  next: \(hint)") }
        }
        if banks.isEmpty, let hint = SoundLibrary.gestureHint(for: q, items: []) {
            lines.append(hint)
        }
        if lines.count == 1 {
            lines.append(
                "Try a shorter action or material, list every local recording with sound_search {query:\"\", source:\"local\"}, or search online with source:\"online\"."
            )
        }
        lines.append(
            "Paid path for a genuinely missing sound: sound_generate {prompt, purpose:\"effect\"|\"ambience\"|\"score\", dryRun:true} preflights with zero network; free offline path: sound_phrase (sustained voices, notes, texture) and sound_synth. Never fill a requested score with silence."
        )
        return lines.joined(separator: "\n")
    }

    func soundImportTool() -> Tool {
        Tool(
            name: "sound_import",
            description:
                "Import a local or online recording by id, log credits and optionally place. at = file start. For marked recordings use contact_at instead to sync its marked action.",
            schema: schema(
                MCPServer.with(place: [
                    "sound": prop("string", "Id from sound_search"),
                    "contact_at": prop("number", "Scene seconds of local contact. Use instead of at, without reverse."),
                    "name": prop("string"),
                    "trim": prop("number", "Skip s"),
                    "length": prop("number", "s"),
                ]), required: ["sound"])
        ) { [unowned self] a in
            let s = try requireStore()
            let id = try a.str("sound")
            guard id.allSatisfy({ $0.isLetter || $0.isNumber || $0 == "-" }) else {
                throw ToolError("'\(id)' isn't a sound id from sound_search")
            }
            if let sid = a["scene"]?.string {
                let scene = try s.scene(sid)
                if let point = a["contact_at"]?.double, !(0..<scene.duration).contains(point) {
                    throw ToolError("The marked contact must fall inside the scene.")
                }
            }
            let lib = soundLibrary
            let name = a["name"]?.string
            var placement = a
            if MotionRecording.find(id) != nil && placement["level"] == nil && placement["gain"] == nil {
                placement["level"] = -12
            }
            if Music.find(id) != nil && placement["role"] == nil { placement["role"] = "music" }
            if let when = a["contact_at"]?.double {
                guard a["scene"]?.string != nil, a["at"] == nil, a["reverse"]?.bool != true,
                    let point = MotionRecording.find(id).flatMap({ SoundLibrary.motionItem($0).contact })
                        ?? Foley.recordings.first(where: { $0.id == id })?.contact
                else {
                    throw ToolError("contact_at requires scene and a marked local recording without at or reverse.")
                }
                let rate = a["rate"]?.double ?? 1
                guard (0.25...4).contains(rate) else { throw ToolError("Invalid rate") }
                let preRoll = point / rate - (a["trim"]?.double ?? 0)
                guard preRoll >= 0, preRoll < (a["length"]?.double ?? .infinity) else {
                    throw ToolError("The selected range excludes the contact.")
                }
                placement["at"] = .number(when - preRoll)
            }
            let r = try blocking { try await lib.importSound(id, name: name, store: s) }
            var lines = [
                "asset \(info(r.asset, store: s)) — “\(r.item.title)” from \(r.item.source), \(r.item.licenseName)"
                    + (r.item.needsCredit
                        ? "; credit needed: \(r.item.credit) (saved in assets/CREDITS.md)" : "; no credit needed")
            ]
            if let events = r.item.events { lines.append("Take notes before trim and speed changes: " + events) }
            lines += try place(
                r.asset, placement, store: s,
                defaultAs: Music.find(id) == nil && a["role"]?.string == "music" ? "audio" : "sound")
            return text(lines.joined(separator: "\n"))
        }
    }
}
