import ArclightCore
import Foundation

extension MCPServer {
    private static var layoutFields: [String: JSONValue] {
        let ids = prop("array", extra: ["items": prop("array", extra: ["items": prop("string")])])
        return [
            "scene": prop("string"),
            "insets": prop(
                "array", "Safe margins [left,top,right,bottom] px",
                extra: ["items": prop("number")]),
            "allLayers": prop("boolean", "Include 2D artwork. Default false for layout_check, true for scene_refit."),
            "minSize": prop("number", "Minimum effective type size in delivery pixels"),
            "brand": prop("boolean", "Check authored colors and fonts against the project theme"),
            "separate": ids,
            "continuous": ids,
            "typeRules": prop(
                "array",
                "Per-role [{ids:[text ids],minSize?,maxLines?,sameSize?}]. sameSize locks the native size across cuts.",
                extra: ["items": prop("object")]),
            "bars": prop(
                "object",
                "Check settled bars {zero,end,maximum,decimals,rows:[{bar,label,value}],vertical?,prefix?,suffix?,from?}. Screen pixels, values from the brief, from in seconds (last frame by default)."
            ),
        ]
    }

    private static func layoutOptions(_ args: [String: JSONValue], refit: Bool) throws -> LayoutAudit.Options {
        var allowed = Set(layoutFields.keys)
        if refit { allowed.formUnion(["rev", "size", "layers", "dryRun"]) }
        try requireKnown(args, fields: allowed, context: "layout")
        if let bars = args["bars"] { try LayoutAudit.BarScale.checkFields(bars) }
        for rule in args["typeRules"]?.array ?? [] {
            try requireKnown(
                rule.object ?? [:], fields: ["ids", "minSize", "maxLines", "sameSize"], context: "type rule")
        }
        var options = try JSONValue.object(args).decoded(as: LayoutAudit.Options.self)
        if refit, options.allLayers == nil { options.allLayers = true }
        return options
    }

    private static func requireKnown(_ args: [String: JSONValue], fields: Set<String>, context: String) throws {
        if let key = Set(args.keys).subtracting(fields).sorted().first {
            throw ToolError("Unknown \(context) field '\(key)'. Expected \(fields.sorted().joined(separator: ", ")).")
        }
    }

    func layoutCheckTool() -> Tool {
        Tool(
            name: "layout_check",
            description:
                "Check a short scene on EVERY export frame for safe margins, text collisions, type size, brand and exact bar values. "
                + "separate:[[id,id]] tests extra layer/group pairs. continuous:[[before,after]] checks swaps of text or image layers for opacity gaps. For images inspect actual pixels in renders too.",
            schema: schema(Self.layoutFields, required: ["scene"]), readOnly: true
        ) { [unowned self] args in
            let store = try requireStore()
            let scene = try store.scene(args.str("scene"))
            let options = try Self.layoutOptions(args, refit: false)
            let report = try LayoutAudit(
                scene: scene, project: store.project, options: options, assets: store.assetsURL)
            return text("\(scene.id) rev \(scene.rev)\n" + report.summary)
        }
    }

    func sceneRefitTool() -> Tool {
        var fields = Self.layoutFields
        fields["rev"] = prop("integer")
        fields["size"] = prop("array", "New scene [width,height], project unchanged", extra: ["items": prop("integer")])
        fields["dryRun"] = prop("boolean", "Return fit and clearance without saving")
        fields["layers"] = prop(
            "array",
            "Placements {id,x?,y?,scaleBy?,width?,height?,align?,fit?}. x/y move the first key in parent space and translate the entire curve. "
                + "Or {id,contain:[left,top,width,height]} to fit a root artwork group's entire motion proportionally. "
                + "fit:{text?,width,height?,minSize,maxSize?,maxLines,balance?,shared?} wraps plain text in local px. Use one shared name to match sizes across shots.",
            extra: ["items": prop("object")])
        return Tool(
            name: "scene_refit",
            description:
                "Atomically recompose an existing scene in place for a new aspect or longer copy. Keeps ids, timing, sound and keyframe motion. "
                + "Saves only if layout_check clears all frames. See guide('ops') for examples.",
            schema: schema(fields, required: ["scene", "rev", "layers"])
        ) { [unowned self] args in
            let store = try requireStore()
            let scene = try store.scene(args.str("scene"))
            let options = try Self.layoutOptions(args, refit: true)
            guard let rev = try args["rev"]?.decoded(as: Int.self), scene.rev == rev else {
                throw ToolError("Refit needs current rev \(scene.rev). Read scene_get and retry.")
            }
            guard let layers = args["layers"]?.array else { throw ToolError("layers must be an array of placements") }
            for layer in layers {
                try Self.requireKnown(
                    layer.object ?? [:],
                    fields: ["id", "x", "y", "scaleBy", "width", "height", "align", "fit", "contain"],
                    context: "placement")
                if let fit = layer["fit"]?.object {
                    try Self.requireKnown(
                        fit,
                        fields: ["text", "width", "height", "minSize", "maxSize", "maxLines", "balance", "shared"],
                        context: "fit")
                }
            }
            let dry = try args["dryRun"]?.decoded(as: Bool.self) ?? false
            let proposal = try SceneRefit.propose(
                scene: scene, project: store.project,
                size: args["size"]?.decoded(as: [Int].self),
                layers: JSONValue.array(layers).decoded(as: [SceneRefit.Placement].self), assets: store.assetsURL)
            try validate(proposal.scene)
            let report = try LayoutAudit(
                scene: proposal.scene, project: store.project, options: options, assets: store.assetsURL)
            let (w, h) = store.project.size(for: proposal.scene)
            let details = (["\(w)×\(h) · \(proposal.changed.count) changed layers"] + proposal.fits + [report.summary])
                .joined(separator: "\n")
            if dry { return text("Dry run · \(scene.id) rev \(rev) unchanged\n" + details) }
            guard report.passed else {
                throw ToolError("Refit not saved · \(scene.id) rev \(rev) unchanged\n" + details)
            }
            if proposal.scene == scene { return text("Unchanged · \(scene.id) rev \(rev)\n" + details) }
            let saved = try saveValidated(proposal.scene, store: store, expectedRev: rev, summary: "refit \(w)×\(h)")
            return text("saved \(saved.id) rev \(saved.rev)\n" + details)
        }
    }
}
