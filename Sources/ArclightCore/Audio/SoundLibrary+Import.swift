import ArclightPrompts
import Foundation

extension SoundLibrary {
    /// Only trusted catalog records supply local file URLs. An item passed by
    /// a caller can override its fileURL, but not the recording for a known ID.
    private static func bundledItem(_ id: String) throws -> (item: Item, url: URL)? {
        if let take = MotionRecording.find(id) { return (motionItem(take), take.asset) }
        if let track = Music.find(id) { return (musicItem(track), track.asset) }
        if id.hasPrefix("foley-") {
            let row = try recording(id)
            return (localItem(row), row.asset)
        }
        return nil
    }

    public func get(_ id: String) async throws -> Item {
        if let local = try Self.bundledItem(id) { return local.item }
        return try await onlineItem(id)
    }

    private func onlineItem(_ id: String) async throws -> Item {
        if id.hasPrefix("motion-") { throw ImageAIError.failed("Unknown motion recording") }
        if id.hasPrefix("music-") { throw ImageAIError.failed("Unknown bundled music") }
        let v = try await json(
            api.appendingPathComponent("audio").appendingPathComponent(id).appendingPathComponent(""))
        guard let item = Self.item(v) else { throw ImageAIError.failed("sound '\(id)' has no file Arclight can play") }
        return item
    }

    private static func remoteURL(_ item: Item) throws -> URL {
        guard let u = URL(string: item.fileURL), u.scheme == "https" || u.scheme == "http" else {
            throw ImageAIError.failed("sound library: bad file URL")
        }
        return u
    }

    /// Resolve by catalog ID. The synchronous editor path must never fetch a
    /// remote file or suspend between choosing a scene and placing the clip.
    package static func importBundled(
        _ id: String, name: String? = nil, store: ProjectStore
    ) throws -> (item: Item, asset: String)? {
        guard let (item, url) = try bundledItem(id) else { return nil }
        let asset = try AudioFiles.write(
            Data(contentsOf: url), base: AudioFiles.slug(name ?? id), store: store, credit: item.credit)
        return (item, asset)
    }

    public func importSound(
        _ id: String, name: String? = nil, store: ProjectStore
    ) async throws -> (
        item: Item, asset: String
    ) {
        if let local = try Self.importBundled(id, name: name, store: store) { return local }
        let item = try await onlineItem(id)
        let data = try await get(Self.remoteURL(item))
        let asset = try AudioFiles.write(
            data, base: AudioFiles.slug(name ?? item.title), store: store, credit: item.credit)
        ImageAI.log(
            store, op: "sound", model: "openverse/\(item.source)", prompt: item.title, source: item.landing,
            asset: asset)
        return (item, asset)
    }

    public func measure(_ item: Item) async throws -> AudioDescriptors {
        if let local = try Self.bundledItem(item.id) { return try AudioDescriptors.measure(local.url) }
        let data = try await get(Self.remoteURL(item))
        guard data.count <= AudioFiles.maxBytes, let ext = AudioFiles.sniff(data) else {
            throw ImageAIError.failed("not a playable sound")
        }
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("measure-\(UUID().uuidString).\(ext)")
        try data.write(to: tmp)
        defer { try? FileManager.default.removeItem(at: tmp) }
        return try AudioDescriptors.measure(tmp)
    }
}
