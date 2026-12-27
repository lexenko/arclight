import ArclightCore
import Foundation

/// A validated request keeps the recipe and resolved sample path, never the
/// full set of PCM stems. Preview and installation render the same performance.
struct PhrasePrint {
    let id: String
    let phrase: SoundPhrase
    let source: URL?
    let available: Double

    func render() throws -> Stereo {
        guard available > 0 else { throw ToolError("No room to play part '\(id)'.") }
        do {
            return try phrase.render(resolvedSample: source, available: available)
        } catch {
            throw ToolError("Part '\(id)': \(error)")
        }
    }
}

extension SoundPrint {
    func summary(file: String) -> String {
        "\(id) = \(file) · \(Format.number(audio.duration.rounded(places: 3)))s"
    }
}

extension Scene {
    /// Build and validate the whole arrangement before writing any WAVs.
    /// The project store resolves filenames under its lock at commit time.
    @discardableResult
    mutating func stageSound(
        _ id: String, fields: [String: JSONValue], phrase: SoundPhrase? = nil, scoreOffset: Double? = nil
    ) throws -> Double {
        var op = fields
        op["op"] = "sound"
        op["id"] = .string(id)
        op["src"] = "pending.wav"
        if let scoreOffset { op["offset"] = .number(scoreOffset) }
        self = try SceneOps.apply([.object(op)], to: self).scene
        guard let index = sounds?.firstIndex(where: { $0.id == id }) else {
            throw ToolError("Invalid clip id.")
        }
        if let phrase { sounds?[index].phrase = phrase }
        if let scoreOffset { sounds?[index].offset = scoreOffset }
        return sounds?[index].offset ?? 0
    }
}

extension MCPServer {
    func saveScore(
        _ scene: Scene, parts: [PhrasePrint], store: ProjectStore, summary: String
    ) throws -> (scene: Scene, lines: [String]) {
        try validate(scene)
        var lengths: [Double] = []
        let saved = try store.save(
            scene: scene, printing: parts, id: \.id,
            render: { part in
                let audio = try part.render()
                lengths.append(audio.duration)
                return audio
            },
            expectedRev: scene.rev, summary: summary, source: .ai, validate: validate)
        invalidatePreview(saved)
        let lines = zip(parts, lengths).map { part, duration in
            "\(part.id) = \(saved.sound(part.id)?.src ?? "?") · \(Format.number(duration.rounded(places: 3)))s"
        }
        return (saved, lines)
    }

    func savePrinted(_ scene: Scene, parts: [SoundPrint], store: ProjectStore, summary: String) throws -> Scene {
        try validate(scene)
        let saved = try store.save(
            scene: scene, printing: parts, expectedRev: scene.rev, summary: summary, source: .ai, validate: validate)
        invalidatePreview(saved)
        return saved
    }
}
