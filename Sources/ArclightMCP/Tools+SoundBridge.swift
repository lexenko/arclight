import ArclightCore
import ArclightPrompts
import Foundation

extension MCPServer {
    static let bridgeClipFields: Set<String> = [
        "src", "trim", "length", "gain", "fadeIn", "fadeOut", "mute", "pitch", "rate", "lowpass", "highpass",
        "reverb", "space", "reverse", "pan", "duck", "role", "eq", "width", "automation",
    ]

    private func bridgeMarkedContact(src: String, id: String) -> Double? {
        if let motion = MotionRecording.find(src) ?? MotionRecording.find(id) {
            return SoundLibrary.motionItem(motion).contact
        }
        return Foley.recordings.first(where: { $0.id == src || $0.id == id })?.contact
    }

    private func bridgeFileDuration(_ clip: AudioRef, store s: ProjectStore) throws -> Double {
        _ = try AudioReviewPreparer.assetURL(clip.src, store: s)
        let url = SceneAudio.url(clip, assets: s.assetsURL)
        guard let info = SceneAudio.info(url), info.duration > 0 else {
            throw ToolError("Unreadable audio '\(clip.src)'.")
        }
        return info.duration
    }

    private func bridgeClip(
        _ value: JSONValue, existing: AudioRef?, extraKeys: Set<String>, direction: String
    ) throws -> (clip: AudioRef, fields: [String: JSONValue], promote: Bool) {
        guard let fields = value.object else { throw ToolError("\(direction) must be an object.") }
        guard let id = fields["id"]?.string, !id.isEmpty, id.count <= 90 else {
            throw ToolError("\(direction) needs an id.")
        }
        let allowed = Self.bridgeClipFields.union(["id", "promote"]).union(extraKeys)
        let unknown = Set(fields.keys).subtracting(allowed)
        guard unknown.isEmpty else {
            throw ToolError("Unknown \(direction) field(s): \(unknown.sorted().joined(separator: ", ")).")
        }
        var obj: [String: JSONValue]
        if let existing {
            obj = (try? JSONValue(encoding: existing).object) ?? ["src": .string(existing.src)]
        } else {
            obj = [:]
            guard let src = fields["src"]?.string, !src.isEmpty else {
                throw ToolError("'\(id)' is new — supply src (an audio file in assets/).")
            }
            obj["src"] = .string(src)
        }
        for key in Self.bridgeClipFields { if let v = fields[key], v != .null { obj[key] = v } }
        guard let src = obj["src"]?.string, !src.isEmpty else {
            throw ToolError("'\(id)' needs a source file in assets/.")
        }
        if let old = existing?.src, old != src { obj["phrase"] = nil }
        obj["id"] = .string(id)
        var clip = try JSONValue.object(obj).decoded(as: AudioRef.self)
        if clip.role == nil { clip.role = "sfx" }
        return (clip, fields, fields["promote"]?.bool == true)
    }

    func soundBridgeTool() -> Tool {
        Tool(
            name: "sound_bridge",
            description:
                "Place cross-scene J-cuts (incoming starts leadMs before the cut) and L-cuts (outgoing ends carryMs after the cut including its release) on the joined project soundtrack. Resolves the cut sample from actual scene frame counts, aligns a marked contact to ±1 sample with align:\"contact\", upserts clips by ID without touching unrelated soundtrack clips, and refuses double playback unless promote:true moves a scene clip onto the soundtrack. Re-run after picture edits.",
            schema: schema(
                [
                    "cut": prop("string", "Boundary as <sceneId>.in (the cut into that scene)"),
                    "incoming": prop(
                        "object",
                        "J-cut clip: {id, src?, leadMs, align:start|contact, contact?, role, gain, trim, rate, reverse?, ...}"
                    ),
                    "outgoing": prop(
                        "object",
                        "L-cut clip: {id, src?, at?, carryMs, role, gain, trim, rate, ...}"),
                    "promote": prop("boolean", "Allow moving matching scene sound clips onto the soundtrack"),
                    "preview": prop("boolean", "Report placement without saving"),
                ], required: ["cut"])
        ) { [unowned self] a in
            try handleBridge(a)
        }
    }

    private struct BridgePart {
        let clip: AudioRef
        let placement: SoundBridge.Placement
        let promote: Bool
    }

    private func incomingBridge(
        _ value: JSONValue, tracks: [AudioRef], store s: ProjectStore, cut: SoundBridge.Cut
    ) throws -> BridgePart {
        let parsed = try bridgeClip(
            value, existing: tracks.first { $0.id == value["id"]?.string },
            extraKeys: ["leadMs", "align", "contact"], direction: "incoming")
        guard parsed.fields["at"] == nil else {
            throw ToolError("incoming offset is computed from cut and leadMs; do not pass at.")
        }
        guard let lead = parsed.fields["leadMs"] else {
            throw ToolError("incoming needs leadMs (milliseconds before the cut).")
        }
        let leadMs = try finiteNumber(lead, "incoming.leadMs")
        let align = parsed.fields["align"]?.string ?? "start"
        guard ["start", "contact"].contains(align) else {
            throw ToolError("incoming.align must be start or contact.")
        }
        let fileDuration = try bridgeFileDuration(parsed.clip, store: s)
        var contact: Double?
        if align == "contact" {
            if let raw = parsed.fields["contact"], raw != .null {
                contact = try finiteNumber(raw, "incoming.contact")
            } else {
                contact = bridgeMarkedContact(src: parsed.clip.src, id: parsed.clip.id ?? "")
            }
            guard contact != nil else {
                throw ToolError(
                    "contact alignment needs contact seconds in the source or a marked recording id.")
            }
        }
        let placed = try SoundBridge.incoming(
            parsed.clip, leadMs: leadMs, contact: contact, fileDuration: fileDuration, cutSample: cut.sample)
        return BridgePart(clip: placed.clip, placement: placed.placement, promote: parsed.promote)
    }

    private func outgoingBridge(
        _ value: JSONValue, tracks: [AudioRef], store s: ProjectStore, cut: SoundBridge.Cut
    ) throws -> BridgePart {
        let parsed = try bridgeClip(
            value, existing: tracks.first { $0.id == value["id"]?.string },
            extraKeys: ["carryMs", "at"], direction: "outgoing")
        guard parsed.fields["length"] == nil else {
            throw ToolError("outgoing end is set by carryMs; remove length.")
        }
        guard let raw = parsed.fields["carryMs"] else {
            throw ToolError("outgoing needs carryMs (milliseconds after the cut).")
        }
        let carryMs = try finiteNumber(raw, "outgoing.carryMs")
        var clip = parsed.clip
        if let atValue = parsed.fields["at"], atValue != .null {
            let at = try finiteNumber(atValue, "outgoing.at")
            guard abs(at) <= 86400 else { throw ToolError("outgoing.at is outside the timeline range.") }
            clip.offset = at
        } else if tracks.first(where: { $0.id == clip.id }) == nil {
            throw ToolError("'\(clip.id ?? "")' is new — supply at (its start on the joined timeline).")
        }
        let fileDuration = try bridgeFileDuration(clip, store: s)
        let placed = try SoundBridge.outgoing(
            clip, carryMs: carryMs, fileDuration: fileDuration, cutSample: cut.sample)
        return BridgePart(clip: placed.clip, placement: placed.placement, promote: parsed.promote)
    }

    private func handleBridge(_ a: [String: JSONValue]) throws -> [JSONValue] {
        let s = try requireStore()
        let cutArg = try a.str("cut")
        guard cutArg.hasSuffix(".in") else { throw ToolError("cut must look like \"sceneB.in\".") }
        let sceneID = String(cutArg.dropLast(3))
        guard !sceneID.isEmpty else { throw ToolError("cut must name a scene before .in.") }
        let scenes = s.orderedScenes
        let fps = scenes.first?.fps ?? s.project.fps
        let cut = try SoundBridge.cut(scenes: scenes, fps: fps, before: sceneID)
        guard a["incoming"] != nil || a["outgoing"] != nil else {
            throw ToolError("Give incoming (J-cut), outgoing (L-cut), or both.")
        }
        let tracks = s.project.soundtrack ?? []
        let preview = a["preview"]?.bool == true
        let topPromote = a["promote"]?.bool == true
        var parts: [BridgePart] = []
        if let value = a["incoming"], value != .null {
            parts.append(try incomingBridge(value, tracks: tracks, store: s, cut: cut))
        }
        if let value = a["outgoing"], value != .null {
            parts.append(try outgoingBridge(value, tracks: tracks, store: s, cut: cut))
        }
        let clips = parts.map(\.clip)
        guard Set(clips.compactMap(\.id)).count == clips.count else {
            throw ToolError("incoming and outgoing need different ids.")
        }
        // Prevent double playback of clips that are still scene sounds unless promoted.
        var removals: [String: [String]] = [:]
        var promoted: [String] = []
        for part in parts {
            let id = part.clip.id ?? ""
            let owners = scenes.filter { $0.sound(id) != nil }
            guard !owners.isEmpty else { continue }
            guard part.promote || topPromote else {
                let names = owners.map(\.id).joined(separator: ", ")
                throw ToolError(
                    "'\(id)' already plays as a scene sound in \(names). Pass promote:true to move it onto the joined soundtrack (removes the scene clip so it never plays twice)."
                )
            }
            for owner in owners {
                removals[owner.id, default: []].append(id)
                promoted.append("\(id) from \(owner.id)")
            }
        }
        let updated = SoundBridge.upsert(tracks, clips)
        var project = s.project
        project.soundtrack = updated.isEmpty ? nil : updated
        try project.validateSoundtrack()
        let oldIDs = Set(tracks.compactMap(\.id))
        let added = clips.filter { !oldIDs.contains($0.id ?? "") }.count
        let changed = clips.count - added
        var lines = [
            "bridge \(cutArg) · cut \(Format.number(cut.time.rounded(places: 3)))s (sample \(cut.sample), fps \(Format.number(fps)))"
        ]
        lines += parts.map { bridgeDescription($0.placement) }
        if !promoted.isEmpty {
            lines.append((preview ? "would promote " : "promoted ") + promoted.joined(separator: ", "))
        }
        if !preview {
            for (sceneID, ids) in removals.sorted(by: { $0.key < $1.key }) {
                guard let scene = scenes.first(where: { $0.id == sceneID }) else { continue }
                let ops: [JSONValue] = ids.map { ["op": "sound", "id": .string($0), "remove": true] }
                let applied = try SceneOps.apply(ops, to: scene).scene
                _ = try saveValidated(
                    applied, store: s, expectedRev: scene.rev,
                    summary: "promote \(ids.joined(separator: ", ")) to soundtrack")
            }
            try s.update(project: project)
        }
        lines.append(
            "soundtrack: \(updated.count) clips (\(added) added, \(changed) updated, \(tracks.count) preserved) · "
                + (preview ? "preview only, not saved" : "saved · re-run after picture edits to re-resolve the cut")
        )
        return text(lines.joined(separator: "\n"))
    }

    private func bridgeDescription(_ placement: SoundBridge.Placement) -> String {
        let direction = placement.isIncoming ? "incoming" : "outgoing"
        var line =
            "\(direction) \(placement.id): offset \(Format.number(placement.offset.rounded(places: 3)))s (sample \(placement.offsetSample))"
        if let contact = placement.contact {
            line += " · contact \(Format.number(contact.rounded(places: 3)))s"
        }
        if let lead = placement.lead { line += " · lead \(Format.number(lead.rounded(places: 3)))s" }
        if let roll = placement.preRoll { line += " · pre-roll \(Format.number(roll.rounded(places: 3)))s" }
        if let length = placement.length {
            line += " · length \(Format.number(length.rounded(places: 3)))s"
        }
        line +=
            " · end \(Format.number(placement.end.rounded(places: 3)))s"
            + (placement.isIncoming ? "" : " (sample \(placement.endSample))")
        if let tail = placement.tail {
            line += " · tail \(Format.number(tail.rounded(places: 3)))s"
        }
        if let truncation = placement.truncation, truncation > 0.0005 {
            line += " · truncation \(Format.number(truncation.rounded(places: 3)))s"
        }
        if let shortfall = placement.shortfall, shortfall > 0.0005 {
            line += " · shortfall \(Format.number(shortfall.rounded(places: 3)))s (take ends early)"
        }
        if placement.skipped > 0.0005 {
            line += " · skipped \(Format.number(placement.skipped.rounded(places: 3)))s before 0"
        }
        return line
    }
}
