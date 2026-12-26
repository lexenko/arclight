import AVFoundation
import Foundation
import Testing

@testable import ArclightCore

@Suite(.serialized)
struct ExportPlanTests {
    private let project = Project(name: "two cuts", size: [320, 180])
    private let shot = Scene(id: "one", duration: 0.43)

    private func plan(_ options: ExportOptions) throws -> ExportPlan {
        var second = Scene(id: "two", duration: 0.25)
        second.size = [640, 360]
        return try ExportPlan(scenes: [shot, second], project: project, options: options) { _ in }
    }

    @Test func frameRateRoundingResetsTimeAndScaleAtACut() throws {
        var options = ExportOptions()
        options.fps = 23.976
        options.scale = 0.753
        let movie = try plan(options)
        #expect(movie.timeline.counts == [11, 6])
        #expect(movie.frame(10).time == 10 / 23.976)
        let next = movie.frame(11)
        #expect(next.scene.id == "two" && next.time == 0)
        #expect(next.scale == 240.0 / 640)
        #expect(movie.movieSize.height == 136)
        options.format = .png
        let png = try plan(options)
        #expect(png.timeline.counts == movie.timeline.counts)
        #expect(png.frame(11).scale == 0.753 / 2)
        #expect(png.frame(16).local == 5)
    }

    @Test func rejectsInvalidTimeAndBitrateBeforeTheCodecSeesThem() throws {
        var options = ExportOptions()
        for bad in [Double.infinity, -.infinity, .nan, 1e300, -1, 0] {
            options.bitrateMbps = bad
            let movie = try plan(options)
            #expect(throws: ModelError.self) { try MovieEncoder.videoSettings(movie) }
        }
        for bad in [Double.infinity, -.infinity, .nan, 1e300] {
            let scene = Scene(id: "one", duration: bad)
            #expect(throws: ModelError.self) {
                try ExportPlan(scenes: [scene], project: project, options: options) { _ in }
            }
        }
    }

    @Test func previewKeepsInvalidShotsAddressableWithoutTrapping() throws {
        let scenes = [Double.infinity, -.infinity, .nan, -1e300, 1e300, -1, 0, 1].enumerated().map {
            Scene(id: String($0.offset), duration: $0.element)
        }
        for fps in [0.0, -1, .nan, .infinity, 30] {
            let timeline = ProjectTimeline(scenes: scenes, fps: fps)
            #expect(timeline.fps == 30)
            #expect(timeline.counts == [1, 1, 1, 1, 1, 1, 1, 30])
            #expect(timeline.locate(seconds: 1e300)?.index == 7)
            #expect(timeline.locate(seconds: -.infinity) == nil)
        }
        let negative = Scene(id: "still", duration: -1e300)
        let preview = try ExportPlan(scenes: [negative], project: project, options: ExportOptions()) { _ in }
        #expect(preview.timeline.frames == 1)
    }

    @Test func videoSettingsRespectCodecAndAlpha() throws {
        var options = ExportOptions()
        options.bitrateMbps = 3.25
        options.transparent = true
        for format in [ExportFormat.mp4, .hevc, .prores] {
            options.format = format
            let movie = try plan(options)
            let settings = try MovieEncoder.videoSettings(movie)
            #expect(settings[AVVideoCodecKey] as? AVVideoCodecType == format.codec)
            #expect(movie.transparent == (format == .prores))
            let compression = settings[AVVideoCompressionPropertiesKey] as? [String: Any]
            if format == .prores {
                #expect(compression == nil)
            } else {
                #expect(compression?[AVVideoAverageBitRateKey] as? Int == 3_250_000)
                #expect((compression?[AVVideoProfileLevelKey] != nil) == (format == .mp4))
            }
        }
    }

    @Test(.requiresMetal) func restoresIsolationOnCancellationAndPreflightFailure() throws {
        let temp = try TempProject("failed-export")
        defer { temp.remove() }
        let renderer = try Renderer()
        renderer.draft = true
        renderer.only = ["selection"]
        let exporter = Exporter(renderer: renderer)
        let url = temp.url.appendingPathComponent("movie.mp4")
        var options = ExportOptions()
        options.fps = 0.000001
        #expect(throws: ModelError.self) {
            try exporter.export(scene: shot, project: project, assets: nil, to: url, options: options)
        }
        #expect(renderer.draft && renderer.only == ["selection"])
        var cancelled = false
        exporter.isCancelled = { cancelled }
        #expect(throws: CancellationError.self) {
            try exporter.export(scene: shot, project: project, assets: nil, to: url, options: ExportOptions()) { _, _ in
                #expect(!renderer.draft && renderer.only == nil)
                cancelled = true
            }
        }
        #expect(renderer.draft && renderer.only == ["selection"])
        #expect(!FileManager.default.fileExists(atPath: url.path))
    }
}
