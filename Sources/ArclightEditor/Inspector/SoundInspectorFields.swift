import ArclightCore

/// Route schema matches and custom-control keywords together. Keep schema
/// order, and never offer a second generic editor for a dedicated mix control.
struct SoundInspectorFields {
    private static let listField = Schema.sceneFields.first { $0.name == "sounds" }
    private static let audioField = Schema.sceneFields.first { $0.name == "audio" }

    let root: Field?
    let parameters: [ClipMixParameter]
    let timing: [Field]
    let source: [Field]
    let advanced: [Field]
    let showsIntensity: Bool
    let showsAudition: Bool
    let showsTiming: Bool
    let showsToneAndSpace: Bool
    let showsDuckingHelp: Bool
    var showsAdvanced: Bool { showsIntensity || !source.isEmpty || !advanced.isEmpty || showsDuckingHelp }

    init(isReference: Bool, looping: Bool, query: String) {
        root = isReference ? Self.audioField : Self.listField
        let fields = root?.subSchema?.fields.filter { $0.name != "id" && $0.matches(query) } ?? []
        func matches(_ words: String) -> Bool { query.isEmpty || words.contains(query) }

        var times: [Field] = [], sources: [Field] = [], other: [Field] = []
        var intensity = false, roleOrMute = false, loop = false
        for field in fields {
            switch field.name {
            case "role", "mute": roleOrMute = true
            case "offset", "trim", "length": times.append(field)
            case "loop": loop = true
            case "minimumIntensity": intensity = true
            case "src": sources.append(field)
            default:
                if ClipMixParameter(rawValue: field.name) == nil { other.append(field) }
            }
        }
        source = sources
        advanced = other
        showsIntensity = intensity
        parameters = ClipMixParameter.allCases.filter {
            matches($0.keywords) || fields.contains(where: $0.matchesField)
        }
        showsAudition = roleOrMute || matches("role stem score ambience foley voice solo mute preview loop")
        showsTiming =
            loop || !times.isEmpty
            || matches("follow nudge duplicate timing offset repeat playback loop crossfade seam length duration end")
        timing = looping ? times.filter { $0.name != "length" } : times
        showsToneAndSpace = matches(
            "tone warm bright eq lowpass highpass filter space distance reverb dry room hall cathedral width tail shared send wet"
        )
        showsDuckingHelp = matches("duck voice sidechain")
    }
}
