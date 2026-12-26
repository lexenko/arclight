import Foundation
import Testing

@testable import ArclightCore

struct GestureMorphRenderingTests {
    private let spec = GestureMorph.Spec(
        contacts: [0, 0.05, 0.089], beats: [0, 0.04, 0.08], lambda: 0.5, omitBeat: 2, lock: [2],
        midi: [53.5, 53.5, 68], keepTransientMs: 2, rubMs: 45, duration: 0.09)

    @Test func unrepresentableAndOutOfRangeSourceOffsetsThrow() throws {
        let source = Stereo(l: [Float](repeating: 0.5, count: 32), r: [Float](repeating: 0.1, count: 32))
        for offset in [-1, .nan, Double.infinity, .greatestFiniteMagnitude, 32 / Stereo.rate] {
            #expect(throws: ModelError.self) {
                try GestureMorph.render(source: source, contact: offset, spec: spec)
            }
        }
        #expect(throws: ModelError.self) {
            try GestureMorph.render(source: Stereo(l: source.l, r: []), contact: 0, spec: spec)
        }
    }

    @Test func shortClickUsesTheAttackAndTheLastGrainIsTrimmedAtThePartBoundary() throws {
        var source = Stereo(count: 64)
        source.l[32] = 1
        source.r[32] = 0.5
        let output = try GestureMorph.render(source: source, contact: 32 / Stereo.rate, spec: spec)
        #expect(output.timing.active == [0, 2])
        #expect(output.timing.omittedTime == 0.045)
        #expect(output.timing.samples == [0, 4272])
        for lane in [output.transient, output.rub, output.harmony] {
            #expect(lane.count == 4320)
            #expect(lane.peak > 0)
            #expect(lane.l.allSatisfy { $0.isFinite })
            #expect(lane.r.allSatisfy { $0.isFinite })
        }
        var unique = spec
        unique.midi = [68, 53.5]
        let reordered = try GestureMorph.render(source: source, contact: 32 / Stereo.rate, spec: unique)
        #expect(reordered == output)
    }

    @Test func omittedContactsStillParticipateInTimingValidation() {
        var overlapping = spec
        overlapping.contacts = [0.02, 0.020001, 0.05]
        overlapping.lambda = 0
        #expect(throws: ModelError.self) { try GestureMorph.timing(overlapping) }
    }
}
