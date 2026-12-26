import Foundation
import Testing

@testable import ArclightCore

struct FileInstallTests {
    @Test func completeWritesReplaceAnExistingFileAndFailedWritesKeepIt() throws {
        let project = try TempProject("install")
        defer { project.remove() }
        let target = project.url.appendingPathComponent("processed.caf")
        try Data([1]).write(to: target)
        func siblings() throws -> [String] {
            try FileManager.default.contentsOfDirectory(atPath: project.url.path).sorted()
        }
        let names = try siblings()
        #expect(throws: CancellationError.self) {
            try FileInstall.replace(target, fileExtension: "caf") { staged in
                #expect(staged.pathExtension == "caf")
                try Data([2]).write(to: staged)
                #expect(try Data(contentsOf: target) == Data([1]))
                throw CancellationError()
            }
        }
        #expect(try Data(contentsOf: target) == Data([1]))
        #expect(try siblings() == names)
        try FileInstall.replace(target, fileExtension: "caf") { try Data([3]).write(to: $0) }
        #expect(try Data(contentsOf: target) == Data([3]))
        #expect(try siblings() == names)
    }

    @Test func exclusivePublishTreatsDanglingSymlinksAsOccupied() throws {
        let project = try TempProject("install-link")
        defer { project.remove() }
        let target = project.url.appendingPathComponent("audio.v2.wav")
        let stage = project.url.appendingPathComponent("draft.wav")
        let fs = FileManager.default
        try fs.createSymbolicLink(atPath: target.path, withDestinationPath: "missing")
        try Data([1]).write(to: stage)
        #expect(throws: POSIXError.self) {
            try FileInstall.publish(stage, to: target, collision: .fail)
        }
        let saved = try FileInstall.publish(stage, to: target, collision: .number)
        #expect(saved.lastPathComponent == "audio.v2-2.wav")
        #expect(try Data(contentsOf: saved) == Data([1]))
        #expect(try fs.destinationOfSymbolicLink(atPath: target.path) == "missing")
    }

    @Test func competingWritersKeepEveryOutput() async throws {
        let project = try TempProject("install-race")
        defer { project.remove() }
        let dir = project.url
        let target = dir.appendingPathComponent("print")
        let files = try await withThrowingTaskGroup(of: URL.self) { group in
            for i in UInt8(0)..<12 {
                group.addTask {
                    let stage = dir.appendingPathComponent("stage-\(i)")
                    try Data([i]).write(to: stage)
                    return try FileInstall.publish(stage, to: target, collision: .number)
                }
            }
            return try await group.reduce(into: [URL]()) { $0.append($1) }
        }
        #expect(Set(files).count == 12)
        #expect(try Set(files.map { try Data(contentsOf: $0) }) == Set((UInt8(0)..<12).map { Data([$0]) }))
    }
}
