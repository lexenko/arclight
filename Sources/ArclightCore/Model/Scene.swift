import Foundation

public struct Node: Codable, Equatable, Sendable {
    public var id: String
    public var type: String
    public var parent: String?
    public var name: String?
    public var start: Double?
    public var end: Double?
    public var props: [String: Prop]

    public static let metaKeys: Set<String> = ["id", "type", "parent", "name", "in", "out"]
    public static let types: Set<String> = [
        "group", "text", "shape", "symbol", "image", "repeater", "light", "box", "model",
    ]
    public init(id: String, type: String, parent: String? = nil, props: [String: Prop] = [:]) {
        self.id = id; self.type = type; self.parent = parent; self.props = props
    }

    struct Key: CodingKey {
        var stringValue: String
        var intValue: Int? { nil }
        init(_ s: String) { stringValue = s }
        init?(stringValue: String) { self.stringValue = stringValue }
        init?(intValue: Int) { nil }
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: Key.self)
        id = try c.decode(String.self, forKey: Key("id"))
        type = try c.decode(String.self, forKey: Key("type"))
        parent = try c.decodeIfPresent(String.self, forKey: Key("parent"))
        name = try c.decodeIfPresent(String.self, forKey: Key("name"))
        start = try c.decodeIfPresent(Double.self, forKey: Key("in"))
        end = try c.decodeIfPresent(Double.self, forKey: Key("out"))
        var p: [String: Prop] = [:]
        for k in c.allKeys where !Node.metaKeys.contains(k.stringValue) {
            p[k.stringValue] = try c.decode(Prop.self, forKey: k)
        }
        props = p
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: Key.self)
        try c.encode(id, forKey: Key("id"))
        try c.encode(type, forKey: Key("type"))
        try c.encodeIfPresent(parent, forKey: Key("parent"))
        try c.encodeIfPresent(name, forKey: Key("name"))
        try c.encodeIfPresent(start, forKey: Key("in"))
        try c.encodeIfPresent(end, forKey: Key("out"))
        for (k, v) in props { try c.encode(v, forKey: Key(k)) }
    }
}

public struct Scene: Codable, Equatable, Sendable {
    public var id: String
    public var name: String?
    public var duration: Double
    public var size: [Int]?
    public var fps: Double?
    public var background: Prop?
    public var camera: Prop?
    public var fog: Prop?
    public var ambientSky: Prop?
    public var ambientGround: Prop?
    public var post: Prop?
    public var markers: [Marker]?
    public var audio: AudioRef?
    public var sounds: [AudioRef]?
    public var loudness: Double?
    public var soundIntensity: SoundIntensity?
    public var stemMix: [String: SoundStemMix]?
    public var room: RoomSpace?
    public var nodes: [Node]
    public var draft: Bool?
    public var theme: [String: JSONValue]?
    public var rev: Int

    public init(id: String, duration: Double = 5, nodes: [Node] = []) {
        self.id = id; self.duration = duration; self.nodes = nodes; self.rev = 0
    }

    enum CodingKeys: String, CodingKey {
        case id, name, duration, size, fps, background, camera, fog, ambientSky, ambientGround, post, markers, audio,
            sounds, loudness,
            soundIntensity, stemMix, room, nodes,
            draft, theme,
            rev
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        name = try c.decodeIfPresent(String.self, forKey: .name)
        duration = try c.decodeIfPresent(Double.self, forKey: .duration) ?? 5
        size = try c.decodeIfPresent([Int].self, forKey: .size)
        fps = try c.decodeIfPresent(Double.self, forKey: .fps)
        background = try c.decodeIfPresent(Prop.self, forKey: .background)
        camera = try c.decodeIfPresent(Prop.self, forKey: .camera)
        fog = try c.decodeIfPresent(Prop.self, forKey: .fog)
        ambientSky = try c.decodeIfPresent(Prop.self, forKey: .ambientSky)
        ambientGround = try c.decodeIfPresent(Prop.self, forKey: .ambientGround)
        post = try c.decodeIfPresent(Prop.self, forKey: .post)
        markers = try c.decodeIfPresent([Marker].self, forKey: .markers)
        audio = try c.decodeIfPresent(AudioRef.self, forKey: .audio)
        sounds = try c.decodeIfPresent([AudioRef].self, forKey: .sounds)
        soundIntensity = try c.decodeIfPresent(SoundIntensity.self, forKey: .soundIntensity)
        stemMix = try c.decodeIfPresent([String: SoundStemMix].self, forKey: .stemMix)
        room = try c.decodeIfPresent(RoomSpace.self, forKey: .room)
        loudness = try c.decodeIfPresent(Double.self, forKey: .loudness)
        nodes = try c.decodeIfPresent([Node].self, forKey: .nodes) ?? []
        draft = try c.decodeIfPresent(Bool.self, forKey: .draft)
        theme = try c.decodeIfPresent([String: JSONValue].self, forKey: .theme)
        rev = try c.decodeIfPresent(Int.self, forKey: .rev) ?? 0
    }

    public func node(_ id: String) -> Node? { nodes.first { $0.id == id } }

    public var isDraft: Bool { draft == true }

    public func theme(over project: [String: JSONValue]) -> [String: JSONValue] {
        guard let theme, !theme.isEmpty else { return project }
        return project.merging(theme) { $1 }
    }

    public func marker(_ name: String) -> Marker? { markers?.first { $0.name == name } }

    public func includesSound(_ ref: AudioRef) -> Bool {
        if ref.role == "voice" { return true }
        switch soundIntensity ?? .full {
        case .full: return true
        case .balanced: return ref.minimumIntensity != .full
        case .sparse: return (ref.minimumIntensity ?? .sparse) == .sparse
        }
    }

    public var arrangedSounds: [AudioRef] { (sounds ?? []).filter(includesSound) }

    public var audibleClips: [AudioRef] {
        var out: [AudioRef] = []
        if let audio, isClipPersistentlyAudible(audio, isReference: true) { out.append(audio) }
        out += arrangedSounds.filter { isClipPersistentlyAudible($0, isReference: false) }
        return out
    }

    public func sound(_ id: String) -> AudioRef? { sounds?.first { $0.id == id } }
}

public struct Marker: Codable, Equatable, Sendable {
    public var name: String
    public var t: Double
    public var color: String?
    public init(name: String, t: Double, color: String? = nil) { self.name = name; self.t = t; self.color = color }
}

/// Each denser arrangement adds whole parts without changing any saved mute,
/// gain, timing or source. Untagged clips are present in all arrangements.
public enum SoundIntensity: String, Codable, Sendable, CaseIterable {
    case sparse, balanced, full
}

public struct AudioRef: Codable, Equatable, Sendable {
    public var phrase: SoundPhrase?
    public var follow: String?
    public var minimumIntensity: SoundIntensity?
    public var id: String?
    public var src: String
    public var offset: Double?
    public var trim: Double?
    public var gain: Double?
    public var fadeIn: Double?
    public var fadeOut: Double?
    public var length: Double?
    public var pitch: Double?
    public var rate: Double?
    public var lowpass: Double?
    public var highpass: Double?
    public var reverb: Double?
    public var space: String?
    public var reverse: Bool?
    public var pan: Double?
    public var duck: Double?
    public var mute: Bool?
    public var role: String?
    public var eq: [Double]?
    public var width: Double?
    public var automation: [[Double]]?
    public var send: Double?
    public var loop: Bool?
    public var loopFade: Double?
    public init(src: String) { self.src = src }
}

public struct LanguageVariant: Codable, Equatable, Sendable {
    public var text: [String: String] = [:]
    public var images: [String: String] = [:]
    public init() {}
}

public struct Project: Codable, Equatable, Sendable {
    public var name: String
    public var size: [Int]
    public var fps: Double
    public var theme: [String: JSONValue]
    public var scenes: [String]
    public var thumbnails: [String]
    public var languages: [String: LanguageVariant] = [:]
    public var language: String?
    public var activeVariant: LanguageVariant? { language.flatMap { languages[$0] } }
    public var workspace: String?
    public var soundtrack: [AudioRef]?
    public var soundTail: Double?
    public var audioDirection: AudioDirection?

    public init(
        name: String, size: [Int] = [1920, 1080], fps: Double = 30, theme: [String: JSONValue] = Project.defaultTheme
    ) {
        self.name = name; self.size = size; self.fps = fps; self.theme = theme; self.scenes = []
        self.thumbnails = []
    }

    public static let defaultTheme: [String: JSONValue] = [
        "bg": "#000000", "fg": "#F2EFE6", "muted": "#7A7A7A", "accent": "#FFFFFF",
        "display": "HelveticaNeue-CondensedBlack", "body": "HelveticaNeue-Medium",
    ]

    enum CodingKeys: String, CodingKey {
        case name, size, fps, theme, scenes, thumbnails, workspace, languages, language, soundtrack, soundTail,
            audioDirection, formatVersion
    }
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        // This beta writes unversioned indexes only. Re-encoding a newer index would discard its fields.
        guard !c.contains(.formatVersion) else {
            throw ModelError.invalid(
                "Unsupported project format version. Open this project with the version that created it.")
        }
        name = try c.decodeIfPresent(String.self, forKey: .name) ?? "Untitled"
        size = try c.decodeIfPresent([Int].self, forKey: .size) ?? [1920, 1080]
        fps = try c.decodeIfPresent(Double.self, forKey: .fps) ?? 30
        theme = try c.decodeIfPresent([String: JSONValue].self, forKey: .theme) ?? Project.defaultTheme
        scenes = try c.decodeIfPresent([String].self, forKey: .scenes) ?? []
        thumbnails = try c.decodeIfPresent([String].self, forKey: .thumbnails) ?? []
        languages = try c.decodeIfPresent([String: LanguageVariant].self, forKey: .languages) ?? [:]
        language = try c.decodeIfPresent(String.self, forKey: .language)
        workspace = try c.decodeIfPresent(String.self, forKey: .workspace)
        soundtrack = try c.decodeIfPresent([AudioRef].self, forKey: .soundtrack)
        soundTail = try c.decodeIfPresent(Double.self, forKey: .soundTail)
        audioDirection = try c.decodeIfPresent(AudioDirection.self, forKey: .audioDirection)
        try validateSoundtrack()
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(name, forKey: .name)
        try c.encode(size, forKey: .size)
        try c.encode(fps, forKey: .fps)
        try c.encode(theme, forKey: .theme)
        try c.encode(scenes, forKey: .scenes)
        if !thumbnails.isEmpty { try c.encode(thumbnails, forKey: .thumbnails) }
        if !languages.isEmpty { try c.encode(languages, forKey: .languages) }
        try c.encodeIfPresent(language, forKey: .language)
        try c.encodeIfPresent(workspace, forKey: .workspace)
        try c.encodeIfPresent(soundtrack, forKey: .soundtrack)
        try c.encodeIfPresent(soundTail, forKey: .soundTail)
        try c.encodeIfPresent(audioDirection, forKey: .audioDirection)
    }

    public func size(for scene: Scene) -> (Int, Int) {
        let s = scene.size ?? size
        return (s.count > 0 ? s[0] : 1920, s.count > 1 ? s[1] : 1080)
    }
}
