import Foundation
import Testing

@testable import ArclightCore

struct ProjectScriptTests {
    @Test func scriptRoundTripAndExcerpt() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let script = String(repeating: "Intro\n", count: 2000) + "# Outro\nКонец"
        try ProjectScript.save(script, project: dir)
        #expect(ProjectScript.read(dir) == script)
        let excerpt = try #require(ProjectScript.excerpt(script, scene: "outro"))
        #expect(excerpt.contains("Конец"))
        #expect(excerpt.count < 2000)
        #expect(throws: Error.self) { try ProjectScript.save("bad\0text", project: dir) }
        #expect(ProjectScript.read(dir) == script)
    }

    @Test func scriptCannotEscapeBundle() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let project = dir.appendingPathComponent("Test.arclight")
        try FileManager.default.createDirectory(at: project, withIntermediateDirectories: true)
        try FileManager.default.createSymbolicLink(
            at: project.appendingPathComponent(".arclight"), withDestinationURL: dir)
        #expect(throws: Error.self) { try ProjectScript.save("test", project: project) }
        #expect(ProjectScript.read(project) == nil)
    }
}
