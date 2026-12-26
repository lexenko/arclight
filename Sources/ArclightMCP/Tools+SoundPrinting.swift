import ArclightCore
import Foundation

/// The score and phrase tools share a cumulative budget, even in preview.
struct RenderedScore {
    private(set) var parts: [SoundPrint] = []
    private var frames = 0

    mutating func append(_ audio: Stereo, id: String) throws {
        frames += audio.count
        guard frames <= 180 * Int(Stereo.rate) else {
            throw ToolError("Split this score into smaller calls (180s total stem duration per call).")
        }
        parts.append(SoundPrint(id: id, audio: audio))
    }

    func assetLines(in scene: Scene) -> [String] {
        parts.map { $0.summary(file: scene.sound($0.id)?.src ?? "?") }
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
    func savePrinted(_ scene: Scene, parts: [SoundPrint], store: ProjectStore, summary: String) throws -> Scene {
        try validate(scene)
        let saved = try store.save(
            scene: scene, printing: parts, expectedRev: scene.rev, summary: summary, source: .ai, validate: validate)
        invalidatePreview(saved)
        return saved
    }
}
