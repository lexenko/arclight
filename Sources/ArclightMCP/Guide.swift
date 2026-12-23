import ArclightCore
import ArclightPrompts

enum Guide {
    static let developTreatment = Prompt.text("Skills/treatment")

    static let instructions = Prompt.text("Runtime/mcp")

    static var topicNames: [String] {
        ["quickstart", "overview", "motion", "animation", "common"] + Schema.nodes.map(\.type) + [
            "project", "scene", "symbols", "effects", "ops", "export", "sound", "direction", "art_direction", "space",
            "thumbnails",
            "recipes", "patterns", "marks",
        ]
    }

    static let aliases: [String: [String]] = [
        "nodes": ["common", "text", "shape", "symbol", "image", "group"],
        "choreography": ["motion"],
        "cinematic": ["motion"],
        "3d": ["space", "box", "model", "repeater", "light", "scene"],
        "spaces": ["space"],
        "room": ["space", "box"],
        "models": ["space", "model"],
        "post": ["scene"],
        "instancer": ["repeater"],
        "repeat": ["repeater"],
        "path": ["symbols"],
        "assets": ["symbols", "image"],
        "artwork": ["symbols", "image"],
        "previews": ["thumbnails"],
        "edit": ["ops"],
        "ai": ["thumbnails"],
        "images": ["thumbnails", "image"],
        "thumbnail": ["thumbnails"],
        "preview": ["thumbnails"],
        "storyboard": ["direction"],
        "styleframes": ["direction"],
        "look": ["direction"],
        "audio": ["sound"],
        "music": ["sound"],
        "sfx": ["sound"],
        "voice": ["sound"],
        "voiceover": ["sound"],
    ]

    static func topic(_ name: String) -> String? {
        let parts = name.split(separator: ",", omittingEmptySubsequences: false).map {
            $0.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        guard !parts.isEmpty, parts.allSatisfy({ !$0.isEmpty }) else { return nil }
        if parts.count == 1 { return singleTopic(parts[0]) }
        var keys: [String] = []
        var seen = Set<String>()
        for p in parts {
            if let alias = aliases[p] {
                for k in alias where seen.insert(k).inserted { keys.append(k) }
            } else if singleTopic(p) != nil {
                if seen.insert(p).inserted { keys.append(p) }
            } else {
                return nil
            }
        }
        if seen.contains("direction") { keys.removeAll { $0 == "art_direction" } }
        return keys.compactMap(singleTopic).joined(separator: "\n\n")
    }

    private static func singleTopic(_ name: String) -> String? {
        if let a = aliases[name] { return a.compactMap(singleTopic).joined(separator: "\n\n") }
        switch name {
        case "quickstart": return quickstart
        case "overview": return overview
        case "motion": return motion
        case "animation": return animation
        case "ops": return ops
        case "export": return export
        case "sound": return sound
        case "recipes": return recipes
        case "patterns": return patterns
        case "marks": return SVGMarks.guide
        case "direction": return direction
        case "art_direction": return ArtDirection.guide
        case "space": return space
        case "thumbnails": return thumbnails
        case "common": return Schema.transformReference
        case "project":
            return Prompt.text("Guide/project")
        case "scene": return Schema.sceneReference
        case "symbols": return symbols
        default:
            guard Schema.node(name) != nil else { return Schema.effectReference(name) }
            return Schema.reference(type: name) + (notes[name].map { "\n\n" + $0 } ?? "")
        }
    }

    static var all: String { topicNames.compactMap(singleTopic).joined(separator: "\n\n") }

    static let quickstart = Prompt.text("Guide/quickstart")

    static let overview = Prompt.text("Guide/overview", ["nodeTypes": Schema.nodes.map(\.type).joined(separator: ", ")])

    static let animation = Prompt.text("Guide/animation")

    static let ops = Prompt.text("Guide/ops")

    static let export = Prompt.text("Guide/export")

    static let sound = Prompt.text("Guide/sound")

    static var symbols: String {
        let all = Symbols.all()
        let packs = Dictionary(grouping: all, by: \.pack).sorted { $0.key < $1.key }
        let list = packs.map { pack, items in
            let names = items.map { $0.id.split(separator: "/").last.map(String.init) ?? $0.id }
            return pack + ": " + names.joined(separator: ", ")
        }
        return Prompt.text("Guide/symbols", ["packs": list.joined(separator: "\n")])
    }

    static let notes: [String: String] = [
        "text": Prompt.text("Guide/text"),
        "repeater": Prompt.text("Guide/repeater"),
    ]

    static let direction = Prompt.text("Guide/direction", ["artDirection": ArtDirection.guide])

    static let space = Prompt.text("Guide/space")

    static let patterns = Prompt.text("Guide/patterns")

    static let recipes = Prompt.text("Guide/recipes")

    static let thumbnails = Prompt.text("Guide/thumbnails", ["presets": ArtboardPresets.names.joined(separator: ", ")])

    static let motion = Prompt.text("Skills/motion")
}
