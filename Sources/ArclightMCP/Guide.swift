import ArclightCore
import ArclightPrompts

extension MCPServer {
    /// Inspect the shipped instructions without opening a project or contacting a provider.
    public static func promptPreview(_ topic: String) -> String? {
        let example = "/Example.arclight"
        switch topic {
        case "list": return (["system", "codex", "mcp"] + Guide.topicNames).joined(separator: "\n")
        case "system": return ChatPrompt.system(instructions: "", projectPath: example)
        case "codex": return CodexChatBackend.systemPrompt(projectPath: example)
        case "mcp": return Guide.externalInstructions
        default: return Guide.topic(topic)
        }
    }
}

enum Guide {
    static let world = Prompt.text("Practice/Skills/world")
    private static let premises = Prompt.text("Practice/Library/Studies/premises").split(separator: "\n")

    /// A different dramatic cause to test, without choosing a style or echoing untrusted input.
    static func challengePremise(_ pitch: String) -> String {
        guard !premises.isEmpty else { return "" }
        let index = Int(ArtDirection.studySeed(pitch) % UInt64(premises.count))
        return "For an open film only, test one alternative before committing. " + premises[index]
            + " Keep the stronger version. Skip this if the maker settled the action. No extra render or approval."
    }

    private static let countershots = Prompt.text("Practice/Library/Studies/countershots").split(separator: "\n")

    /// Only select from shipped text. Never echo a proposed shot back as instructions.
    static func developTreatment(_ pitch: String) -> String {
        let seed = ArtDirection.studySeed(pitch)
        let index = Int(seed % UInt64(countershots.count))
        return Prompt.text("Practice/Skills/treatment", ["countershot": String(countershots[index])])
    }

    static let filmStart = Prompt.text("Runtime/Tools/film-start")
    static let instructions = Prompt.text("Runtime/Capabilities/mcp", ["filmStart": filmStart])

    static let chatInstructions = Prompt.text("Runtime/Capabilities/chat-mcp")
    static let externalInstructions = [
        ChatPrompt.constitution, instructions, ArtDirection.standard, ChatPrompt.workflowSummary,
    ].joined(separator: "\n\n")

    static let knowledgeSections: [(index: String, chapters: [String])] = [
        ("perception", ["attention", "continuity", "causality", "cognitive_load", "anticipation", "emotion"]),
        ("composition", ["hierarchy", "grouping", "balance", "framing", "silhouette", "depth"]),
        ("colour", ["value", "palette", "illumination", "material", "colour_meaning", "colour_script"]),
        ("references", ["construction"]),
        ("timing", ["weight"]),
        ("editing", ["cut"]),
        ("typography", ["legibility"]),
        ("data", ["encoding"]),
        ("sound", ["foley", "spotting", "mixing", "sound_meaning", "scoring"]),
    ]
    static let knowledge = knowledgeSections.flatMap(\.chapters)

    static let skills = [
        "story", "world", "references", "composition", "colour", "timing", "editing", "typography", "data", "product",
        "critique",
    ]

    static var topicNames: [String] {
        ["quickstart", "overview", "motion", "animation", "common"] + Schema.nodes.map(\.type) + [
            "project", "scene", "symbols", "effects", "ops", "export", "sound", "direction", "art_direction", "space",
            "lighting", "thumbnails",
            "recipes", "patterns", "marks", "constitution", "identity", "principles", "perception",
        ] + skills + knowledge
    }

    static let aliases: [String: [String]] = [
        "constitution": ["identity", "principles"],
        "color": ["colour"],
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
        "script": ["story"],
        "screenplay": ["story"],
        "film": ["story", "world"],
        "storyboard": ["direction"],
        "styleframes": ["direction"],
        "look": ["direction"],
        "worlds": ["world"],
        "concept": ["world"],
        "pitch": ["world"],
        "audio": ["sound"],
        "music": ["scoring"],
        "sfx": ["sound"],
        "voice": ["sound"],
        "voiceover": ["sound"],
    ]

    static func topic(_ name: String) -> String? {
        let parts = name.split(separator: ",", omittingEmptySubsequences: false).map {
            $0.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        guard !parts.isEmpty, parts.allSatisfy({ !$0.isEmpty }) else { return nil }
        var seen = Set<String>()
        var keys = parts.flatMap { aliases[$0] ?? [$0] }.filter { seen.insert($0).inserted }
        // Art direction includes the first-viewing questions. Standalone critique also needs them.
        if seen.contains("direction") { keys.removeAll { $0 == "art_direction" } }
        if !seen.isDisjoint(with: ["direction", "art_direction"]) {
            keys.removeAll { $0 == "perception" }
        } else if seen.contains("critique") && !seen.contains("perception") {
            keys.append("perception")
        }
        var sections: [String] = []
        for key in keys {
            guard let body = singleTopic(key) else { return nil }
            sections.append(body)
        }
        return sections.joined(separator: "\n\n")
    }

    private static func singleTopic(_ name: String) -> String? {
        if knowledge.contains(name) { return Prompt.text("Practice/Knowledge/" + name) }
        if skills.contains(name) { return Prompt.text("Practice/Skills/" + name) }
        switch name {
        case "identity": return ChatPrompt.identity
        case "principles": return ChatPrompt.principles
        case "perception": return ArtDirection.perception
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
        case "lighting": return Prompt.text("Runtime/Tools/Guide/lighting")
        case "thumbnails": return thumbnails
        case "common": return Schema.transformReference
        case "project":
            return Prompt.text("Runtime/Tools/Guide/project")
        case "scene": return Schema.sceneReference
        case "symbols": return symbols
        default:
            guard Schema.node(name) != nil else { return Schema.effectReference(name) }
            return Schema.reference(type: name) + (notes[name].map { "\n\n" + $0 } ?? "")
        }
    }

    static var all: String {
        topic(topicNames.joined(separator: ",")) ?? ""
    }

    static let quickstart = Prompt.text("Runtime/Tools/Guide/quickstart", ["filmStart": filmStart])

    static let overview = Prompt.text(
        "Runtime/Tools/Guide/overview", ["nodeTypes": Schema.nodes.map(\.type).joined(separator: ", ")])

    static let animation = Prompt.text("Runtime/Tools/Guide/animation")

    static let ops = Prompt.text("Runtime/Tools/Guide/ops")

    static let export = Prompt.text("Runtime/Tools/Guide/export")

    static let sound = Prompt.text("Runtime/Tools/Guide/sound")

    static var symbols: String {
        let all = Symbols.all()
        let packs = Dictionary(grouping: all, by: \.pack).sorted { $0.key < $1.key }
        let list = packs.map { pack, items in
            let names = items.map { $0.id.split(separator: "/").last.map(String.init) ?? $0.id }
            return pack + ": " + names.joined(separator: ", ")
        }
        return Prompt.text("Runtime/Tools/Guide/symbols", ["packs": list.joined(separator: "\n")])
    }

    static let notes: [String: String] = [
        "image": Prompt.text("Runtime/Tools/Guide/movie"),
        "text": Prompt.text("Runtime/Tools/Guide/text"),
        "repeater": Prompt.text("Runtime/Tools/Guide/repeater"),
    ]

    static let direction = Prompt.text("Runtime/Tools/Guide/direction", ["artDirection": ArtDirection.guide])

    static let space = Prompt.text("Runtime/Tools/Guide/space")

    static let patterns = Prompt.text("Runtime/Tools/Guide/patterns")

    static let recipes = Prompt.text("Runtime/Tools/Guide/recipes")

    static let thumbnails = Prompt.text(
        "Runtime/Tools/Guide/thumbnails", ["presets": ArtboardPresets.names.joined(separator: ", ")])

    static let motion = Prompt.text("Practice/Skills/motion")
}
