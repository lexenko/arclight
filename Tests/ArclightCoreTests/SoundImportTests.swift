import Foundation
import Testing

@testable import ArclightCore

@Suite struct SoundImportTests {
    @Test func simultaneousCreditsKeepEveryEntryAndAnyExistingNotes() async throws {
        let project = try TempProject("credit")
        defer { project.remove() }
        let directory = project.url
        let file = project.store.assetsURL.appendingPathComponent("CREDITS.md")
        let notes = "Sound sources for this edit"
        try notes.write(to: file, atomically: true, encoding: .utf8)
        try await withThrowingTaskGroup(of: Void.self) { group in
            for i in 0..<24 {
                group.addTask {
                    let store = try ProjectStore(url: directory)
                    AudioFiles.credit(store, asset: "hit-\(i).wav", line: "take \(i)")
                }
            }
            try await group.waitForAll()
        }
        let credits = try String(contentsOf: file, encoding: .utf8).components(separatedBy: "\n")
        #expect(credits.first == notes)
        #expect(credits.last == "")
        #expect(credits.count == 26)
        let expected = Set((0..<24).map { "- hit-\($0).wav: take \($0)" })
        #expect(Set(credits.dropFirst().dropLast()) == expected)
    }

    @Test func unreadableCreditsAbortImportAndKeepExistingBytesAndCollidingAssets() async throws {
        let project = try TempProject("credit-error")
        defer { project.remove() }
        let assets = project.store.assetsURL
        let file = assets.appendingPathComponent("CREDITS.md")
        let original = Data([0xff, 0xf1, 0xc1])
        try original.write(to: file)
        let existing = assets.appendingPathComponent("hand.wav")
        try Data([9]).write(to: existing)
        let before = try FileManager.default.contentsOfDirectory(atPath: assets.path).sorted()
        let library = SoundLibrary()
        await #expect(throws: (any Error).self) {
            try await library.importSound("motion-transfer", name: "hand", store: project.store)
        }
        #expect(try Data(contentsOf: file) == original)
        #expect(try Data(contentsOf: existing) == Data([9]))
        #expect(try FileManager.default.contentsOfDirectory(atPath: assets.path).sorted() == before)
    }

    @Test func sameNameImportsCreditTheResolvedFileOnceEach() async throws {
        let project = try TempProject("credit-race")
        defer { project.remove() }
        let root = project.url
        let names = try await withThrowingTaskGroup(of: String.self) { group in
            for _ in 0..<8 {
                group.addTask {
                    let store = try ProjectStore(url: root)
                    return try await SoundLibrary().importSound("motion-settle", name: "hit", store: store).asset
                }
            }
            return try await group.reduce(into: Set<String>()) { $0.insert($1) }
        }
        #expect(names.count == 8)
        let file = project.store.assetsURL.appendingPathComponent("CREDITS.md")
        let credits = try String(contentsOf: file, encoding: .utf8).components(separatedBy: "\n")
        let item = try await SoundLibrary().get("motion-settle")
        let actual = credits.filter { $0.hasPrefix("- ") }
        #expect(actual.count == names.count)
        #expect(Set(actual) == Set(names.map { "- \($0): \(item.credit)" }))
    }

    @Test func linkedCreditsStayIntactAndLocalImportsNeverFetchUnknownIDs() throws {
        let project = try TempProject("credit-link")
        defer { project.remove() }
        let credits = project.store.assetsURL.appendingPathComponent("CREDITS.md")
        let notes = project.url.appendingPathComponent("notes.md")
        try Data([1, 2]).write(to: notes)
        let fs = FileManager.default
        try fs.createSymbolicLink(at: credits, withDestinationURL: notes)
        let before = try fs.contentsOfDirectory(atPath: project.store.assetsURL.path).sorted()
        #expect(try SoundLibrary.importBundled("non-local", store: project.store) == nil)
        #expect(throws: ModelError.self) {
            try SoundLibrary.importBundled("foley-wind", store: project.store)
        }
        #expect(try fs.destinationOfSymbolicLink(atPath: credits.path) == notes.path)
        #expect(try Data(contentsOf: notes) == Data([1, 2]))
        #expect(try fs.contentsOfDirectory(atPath: project.store.assetsURL.path).sorted() == before)
    }
}
