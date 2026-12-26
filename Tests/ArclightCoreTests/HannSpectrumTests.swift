import Foundation
import Testing

@testable import ArclightCore

struct HannSpectrumTests {
    @Test(arguments: [1024, 2048, 4096]) func reusedWindowsIncludeOnlyThisFrame(_ frame: Int) throws {
        var plan = try #require(HannSpectrum(frame: frame))
        let signal = (0..<(frame + 23)).map { Float($0 % 173 - 83) / 100 }
        for offset in [0, 20, -frame / 2, frame - 60, -frame + 1, 3, frame + 73, -frame, 0] {
            plan.analyze(signal, start: offset)
            var expected = try #require(HannSpectrum(frame: frame))
            let padded = (0..<frame).map { signal.indices.contains(offset + $0) ? signal[offset + $0] : Float.zero }
            expected.analyze(padded, start: 0)
            for bin in 0..<(frame / 2) where plan.power(at: bin) != expected.power(at: bin) {
                Issue.record("Unexpected power in bin \(bin) of the frame starting at \(offset)")
                break
            }
        }
    }

    @Test func anImpulseInTheWindowCentreHasFlatPowerAndDoesNotLeakIntoSilence() throws {
        var plan = try #require(HannSpectrum(frame: 2048))
        plan.analyze([0.5], start: -1024)
        for bin in [0, 1, 17, 111, 1023] { #expect(abs(plan.power(at: bin) - 0.25) < 0.00001) }
        plan.analyze([], start: 0)
        #expect((0..<1024).allSatisfy { plan.power(at: $0) == 0 })
    }

    @Test func sheetBoundsTheLaneCountAndRejectsUnrepresentableTimeGuides() throws {
        let audio = Stereo(count: 1536)
        let lane = AudioSheet.Lane(label: "body", from: 0, to: 1)
        let sheet = try AudioSheet.render(audio, lanes: Array(repeating: lane, count: 45))
        #expect(sheet.width == 1400)
        #expect(sheet.height == 240 + 110 + 22 + 28 * 16 + 16)
        for start in [Double.nan, .infinity, -.greatestFiniteMagnitude, .greatestFiniteMagnitude] {
            #expect(throws: ModelError.self) { try AudioSheet.render(audio, start: start) }
        }
    }
}
