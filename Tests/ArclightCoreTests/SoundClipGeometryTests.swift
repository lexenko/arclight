import Foundation
import Testing

@testable import ArclightCore
@testable import ArclightEditor

@MainActor @Suite(.serialized)
struct SoundClipGeometryTests {
    private func placement(fadeIn: Double, fadeOut: Double, duration: Double = 3) -> SoundClipPlacement {
        var ref = AudioRef(src: "source.wav")
        ref.id = "source"
        ref.offset = 0.25
        ref.fadeIn = fadeIn
        ref.fadeOut = fadeOut
        let clip = AudioClip(ref, fileDuration: duration, sceneDuration: 5)
        return SoundClipPlacement(
            key: .sound(id: "source"), ref: ref, clip: clip, peaks: [1, 0, 1], role: .sfx, isReference: false,
            isRoleInferred: false, isMissingMedia: false, isMutedByClip: false, isMutedByStem: false,
            isIntensityExcluded: false, slot: 0)
    }

    @Test func aFadeLongerThanTheAudibleRangeHitsAtItsDrawnPosition() throws {
        let (doc, project) = try makeDoc(scene: Scene(id: "track", duration: 5))
        defer { project.remove() }
        let map = TimeMap(doc: doc, width: 808)
        let clip = placement(fadeIn: 7, fadeOut: 1.2, duration: 8)
        let box = CGRect(x: map.x(clip.clip.start), y: 12, width: map.pps * 8, height: 34)
        let point = CGPoint(x: map.x(clip.clip.audibleEnd), y: box.minY + 6)
        #expect(SoundClipGeometry.hitTest(point, placement: clip, box: box, map: map, showHandles: true) == .fadeIn)
        #expect(SoundClipGeometry.hitTest(point, placement: clip, box: box, map: map, showHandles: false) == .body)
    }

    @Test func priorityAndMinimumWidthsStayInSyncWithVisibleGrips() throws {
        let (doc, project) = try makeDoc(scene: Scene(id: "track", duration: 5))
        defer { project.remove() }
        let map = TimeMap(doc: doc, width: 808)
        let clip = placement(fadeIn: 0, fadeOut: 0)
        func hit(_ width: CGFloat, _ x: CGFloat, _ y: CGFloat) -> SoundClipHit {
            let box = CGRect(x: map.x(clip.clip.start), y: 12, width: width, height: 34)
            let point = CGPoint(x: box.minX + x, y: box.minY + y)
            return SoundClipGeometry.hitTest(point, placement: clip, box: box, map: map, showHandles: true)
        }
        #expect(hit(32, 5, 6) == .fadeIn)
        #expect(hit(32, 27, 6) == .fadeOut)
        #expect(hit(31, 5, 6) == .trimIn)
        #expect(hit(24, 22, 18) == .trimOut)
        #expect(hit(23, 2, 22) == .body)
        #expect(hit(20, 10, 10) == .gain)
        #expect(hit(19, 10, 10) == .body)
        #expect(hit(32, 40, 6) == .none)
    }
}
