import Foundation
import Testing

@testable import ArclightCore

@Suite(.serialized) struct ClipProcessingTests {
    private func testClip(in folder: URL) throws -> URL {
        let url = folder.appendingPathComponent("stereo.wav")
        let left = (0..<8221).map { Float($0 % 19 - 9) / 16 }
        try SceneMix.write(Stereo(l: left, r: left.map { -$0 }), to: url)
        return url
    }

    @Test func cachedAudioDistinguishesFineAdjustments() throws {
        let project = try TempProject("clip-precision")
        defer { project.remove() }
        let source = try testClip(in: project.url)
        var ref = AudioRef(src: source.lastPathComponent)
        ref.width = 0.621
        let first = try #require(ClipFX(ref))
        ref.width = 0.624
        let second = try #require(ClipFX(ref))
        let a = try #require(first.processed(source))
        defer { try? FileManager.default.removeItem(at: a) }
        let b = try #require(second.processed(source))
        defer { try? FileManager.default.removeItem(at: b) }
        #expect(first.processed(source) == a)
        #expect(a != b)
        let direct = project.url.appendingPathComponent("direct.caf")
        try second.render(source, to: direct)
        let cached = try Stereo.read(b)
        let expected = try Stereo.read(direct)
        #expect(cached.l[0] == expected.l[0])
        #expect(cached.l.last == expected.l.last)
        #expect(cached.count == 8221)
    }

    @Test func automationIncludesTheFirstOfDuplicatePointsThenContinuesFromTheLast() throws {
        var ref = AudioRef(src: "stereo.wav")
        ref.automation = [[2, 0.6], [0.5, 1], [1, 0.4], [1, 0.2], [3, 0.3]]
        let fx = try #require(ClipFX(ref))
        #expect(fx.automationGain(at: -1) == 1)
        #expect(fx.automationGain(at: 0.75) == 0.7)
        #expect(fx.automationGain(at: 1) == 0.4)
        #expect(fx.automationGain(at: 1.00001) < 0.201)
        #expect(fx.automationGain(at: 1.5) == 0.4)
        #expect(fx.automationGain(at: 9) == 0.3)
    }

    @Test func automationCursorMatchesRandomAccessAtEverySample() throws {
        var ref = AudioRef(src: "x.wav")
        ref.automation = [[0.0001, 1], [0.002, 0.1], [0.002, 0.3], [0.003, 0.8], [0.103, 0.2]]
        let fx = try #require(ClipFX(ref))
        var next = 0
        for i in 0..<8221 {
            let time = Double(i) / Stereo.rate
            if fx.automationGain(at: time, next: &next) != fx.automationGain(at: time) {
                Issue.record("Different interpolated gain at sample \(i)")
                break
            }
        }
        #expect(next == fx.automation.count)
    }

    @Test func cacheKeysIncludeSubMillisecondPointsAndEveryEffect() throws {
        var ref = AudioRef(src: "x.wav")
        ref.automation = [[0.01, 0], [0.0221, 1]]
        let base = try #require(ClipFX(ref))
        var keys = [base.key]
        func collect(_ property: WritableKeyPath<ClipFX, Double?>, _ x: Double) {
            var fx = base
            for value in [x, x.nextUp] {
                fx[keyPath: property] = value
                keys.append(fx.key)
            }
        }
        collect(\.width, 0.8)
        collect(\.lowpass, 8912)
        collect(\.highpass, 57)
        var fx = base
        fx.automation[1].0 += 0.0001
        keys.append(fx.key)
        fx = base
        fx.eq = [0.2, 0.1, 0]
        keys.append(fx.key)
        fx.eq = [0.2, 0.101, 0]
        keys.append(fx.key)
        #expect(Set(keys).count == keys.count)
    }

    @Test func renderingDoesNotRemoveAnExistingDirectoryAtTheOutputPath() throws {
        let project = try TempProject("clip-occupied")
        defer { project.remove() }
        let source = try testClip(in: project.url)
        var ref = AudioRef(src: source.lastPathComponent)
        ref.reverse = true
        let fx = try #require(ClipFX(ref))
        let directory = project.url.appendingPathComponent("occupied.caf", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
        let sentinel = directory.appendingPathComponent("keep.txt")
        try Data([42]).write(to: sentinel)
        #expect(throws: (any Error).self) { try fx.render(source, to: directory) }
        #expect(try Data(contentsOf: sentinel) == Data([42]))
    }
}
