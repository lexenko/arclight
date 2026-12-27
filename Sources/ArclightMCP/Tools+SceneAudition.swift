import ArclightCore
import ArclightPrompts
import CryptoKit
import Foundation

extension MCPServer {
    static let omitSounds = prop(
        "array",
        "Leave this field out for the complete mix. For a comparison supply at least one sound id to mute. Temporary, leaves the edit and reference track intact.",
        extra: ["items": ["type": "string"], "minItems": 1, "uniqueItems": true])

    static func auditionScene(_ scene: Scene, omitting value: JSONValue?) throws -> Scene {
        guard let value else { return scene }
        guard let list = value.array, !list.isEmpty else { throw ToolError("omit needs a list of sound ids.") }
        var copy = scene
        var ids = Set<String>()
        for item in list {
            guard case .string(let id) = item, !id.isEmpty, ids.insert(id).inserted,
                let clip = scene.sound(id), clip.mute != true, scene.includesSound(clip)
            else { throw ToolError("omit needs distinct scene sounds playing at this intensity.") }
        }
        copy.sounds?.removeAll { $0.id.map(ids.contains) == true }
        return copy
    }

    func authorizeListening(_ scene: Scene, store: ProjectStore, detail: String) throws {
        try authorization.authorize(
            .init(
                capability: .audioReview, operation: "Send this scene excerpt to the current chat model",
                detail: "\(detail). Includes project audio. The WAV becomes part of this conversation.",
                project: store.url.lastPathComponent,
                listeningScope: chat
                    ? .init(connection: listeningConnection, scene: scene.id, author: audioAuthor) : nil))
    }

    func audition(
        _ id: String, omitting omit: JSONValue?, windows: JSONValue?, scope: SceneAuditionScope, start: Double,
        duration: Double, picture: Bool?
    ) throws -> [JSONValue] {
        let store = try requireStore()
        let scene = try Self.auditionScene(store.scene(id), omitting: omit)
        // Music is always project audio, even when every source happens to match a bundled take.
        let isolated = scope == .music ? nil : try Self.bundledScene(scene, store: store, isolate: scope == .foley)
        let selected = isolated ?? scene
        let assets: URL
        if isolated != nil {
            guard let folder = Foley.recordings.first?.asset.deletingLastPathComponent() else {
                throw ToolError("No bundled Foley to audition.")
            }
            assets = folder
        } else {
            guard scope != .foley else { throw ToolError("No bundled Foley to audition.") }
            try AudioReviewPreparer.validateSceneSources(scene, store: store)
            assets = store.assetsURL
        }
        let cuts = try ListeningCuts(windows, start: start, duration: duration, scene: scene)
        let master = try AudioReviewPreparer.sceneMaster(
            selected, assets: assets, soloRole: scope == .music ? .music : nil)
        if scope == .music, !cuts.hasSignal(master) {
            throw ToolError("Silent Score stem in this window. Check music timing, gain and mutes.")
        }
        let clip = try cuts.excerpt(master, scene: scene)
        let draftMix = chat && scene.isDraft && !scene.nodes.isEmpty && scope == .mix
        let frames =
            picture ?? draftMix
            ? [try listeningSheet(cuts, scene: scene, store: store)]
            : []
        var label = "Scene \(id) rev \(scene.rev) · "
        switch scope {
        case .foley: label += "Bundled Foley solo"
        case .music: label += "Music alone (Score stem). Check the full mix for context"
        case .mix: label += "Scene mix"
        }
        if isolated == nil {
            try authorizeListening(scene, store: store, detail: "\(label), \(cuts.ranges)")
        }
        if draftMix {
            label +=
                frames.isEmpty
                ? " · Audio alone. Check this against the proposed frame before pitching."
                : " · Judge these together. What does the sound make you think happened? Check the visible action, distance and tone. Recast any unintended implication before pitching."
        }
        if scope == .foley {
            label += exclusions(in: scene, selected: selected)
            guard cuts.hasSignal(master) else {
                throw ToolError("\(label). Silence in the selected solo window. This does not verify the mix.")
            }
        } else if scope == .mix && omit == nil {
            lastMixAudition = (store.url, scene.id, scene.rev, cuts.ranges, !frames.isEmpty)
        }
        if windows != nil { label += " · Scene cuts \(cuts.ranges), separated by 0.15s. Reel" }
        if omit != nil { label += " (temporary mute comparison)" }
        return listeningResult(clip, label: label, frames: frames)
    }

    private func exclusions(in scene: Scene, selected: Scene) -> String {
        let excluded = scene.audibleClips.compactMap { ref -> String? in
            if ref == scene.audio { return selected.audio == nil ? "scene audio" : nil }
            guard let id = ref.id, selected.sound(id) == nil else { return nil }
            return id
        }
        guard !excluded.isEmpty else { return "" }
        return
            " · NOT HEARD (excluded with their ducking): \(excluded.joined(separator: ", ")). Use scope mix with permission to judge these."
    }

    private func listeningSheet(_ cuts: ListeningCuts, scene: Scene, store: ProjectStore) throws -> JSONValue {
        let times = cuts.pictureTimes
        let images = try listeningFrames(times.map(\.scene), scene: scene, store: store)
        let labels = times.map { String(format: "WAV %.2f · scene %.2f", $0.reel, $0.scene) }
        let sheet = try ContactSheet.tile(images, labels: labels)
        guard let jpg = ContactSheet.jpeg(sheet) else {
            throw ToolError("Could not encode listening frames.")
        }
        return MediaBlock.jpeg(jpg)
    }

    // Match bytes, never a filename or an editable credit. Render from the bundled originals,
    // so changing an asset after classification cannot inject private audio into a Foley preview.
    private static let bundledTakes: (sizes: Set<Int>, names: [Data: String]) = {
        var sizes = Set<Int>()
        var names = [Data: String]()
        for take in Foley.recordings {
            guard let data = try? Data(contentsOf: take.asset) else { continue }
            sizes.insert(data.count)
            names[Data(SHA256.hash(data: data))] = take.asset.lastPathComponent
        }
        return (sizes, names)
    }()

    private static func bundledScene(_ original: Scene, store: ProjectStore, isolate: Bool) throws -> Scene? {
        var scene = original
        var names = [String: String]()
        var excluded = false
        func bundled(_ ref: AudioRef) throws -> AudioRef? {
            guard ref.mute != true, !ref.src.isEmpty else { return nil }
            if names[ref.src] == nil {
                let file = try AudioReviewPreparer.assetURL(ref.src, store: store)
                let attributes = try file.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey])
                if attributes.isRegularFile == true, let size = attributes.fileSize, bundledTakes.sizes.contains(size) {
                    let bytes = try Data(contentsOf: file)
                    names[ref.src] = bundledTakes.names[Data(SHA256.hash(data: bytes))]
                }
            }
            guard let name = names[ref.src] else { excluded = true; return nil }
            var copy = ref
            copy.src = name
            return copy
        }
        scene.audio = try original.audio.flatMap(bundled)
        scene.sounds = try original.arrangedSounds.compactMap(bundled)
        if excluded && !isolate { return nil }
        if scene.audio == nil && (scene.sounds ?? []).isEmpty {
            throw ToolError(
                "No matching original recordings here. Foley solo excludes printed phrases. For the scene use scope mix with permission."
            )
        }
        return scene
    }
}
