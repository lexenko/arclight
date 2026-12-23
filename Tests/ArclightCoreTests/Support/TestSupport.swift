import AVFoundation
import Foundation
import Metal
import Testing

@testable import ArclightCore
@testable import ArclightEditor

let hasMetal: Bool = {
    if ProcessInfo.processInfo.environment["ARCLIGHT_TEST_NO_METAL"] != nil { return false }
    guard let d = MTLCreateSystemDefaultDevice() else { return false }
    return d.makeCommandQueue() != nil
}()

extension Trait where Self == ConditionTrait {
    static var requiresMetal: Self { .enabled(if: hasMetal, "no Metal device (CI runner without GPU)") }
}

struct TempProject {
    let url: URL
    let store: ProjectStore

    init(_ label: String = "test", name: String = "t", scenes: [ArclightCore.Scene] = []) throws {
        url = FileManager.default.temporaryDirectory.appendingPathComponent(
            "arclight-\(label)-\(UUID().uuidString).arclight")
        store = try ProjectStore.create(at: url, name: name)
        for s in scenes { try store.save(scene: s) }
    }

    func remove() { try? FileManager.default.removeItem(at: url) }
}

struct TempDefaults {
    let folder: URL

    init() throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("arclight-defaults-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    func domain(_ name: String) -> String { folder.appendingPathComponent(name).path }

    func suite(_ name: String) throws -> UserDefaults { try #require(UserDefaults(suiteName: domain(name))) }

    func remove() { try? FileManager.default.removeItem(at: folder) }
}

func makeDoc(scene: ArclightCore.Scene) throws -> (doc: EditorDocument, project: TempProject) {
    let p = try TempProject("doc", scenes: [scene])
    return (try EditorDocument(url: p.url), p)
}

func tone(
    _ url: URL, seconds: Double = 2, channels: AVAudioChannelCount = 1, amplitude: (Double) -> Double = { _ in 0.5 }
) throws {
    let rate = 48000.0
    let fmt = AVAudioFormat(standardFormatWithSampleRate: rate, channels: channels)!
    let f = try AVAudioFile(forWriting: url, settings: fmt.settings)
    let n = AVAudioFrameCount(rate * seconds)
    let buf = AVAudioPCMBuffer(pcmFormat: fmt, frameCapacity: n)!
    buf.frameLength = n
    for i in 0..<Int(n) {
        let t = Double(i) / rate
        buf.floatChannelData![0][i] = Float(sin(Double(i) * 2 * .pi * 440 / rate) * amplitude(t))
    }
    try f.write(from: buf)
}

func near(_ a: Double, _ b: Double, _ eps: Double = 1e-6) -> Bool { abs(a - b) <= eps }
func near(_ a: CGFloat, _ b: CGFloat, _ eps: CGFloat = 1e-6) -> Bool { abs(a - b) <= eps }

extension KeychainStore {
    final class MemoryBackend: Backend {
        var values: [String: String] = [:]
        func contains(_ account: String) -> Bool { values[account] != nil }
        func read(_ account: String) -> String? { values[account] }
        func write(_ account: String, _ value: String?) throws { values[account] = value }
    }
}
