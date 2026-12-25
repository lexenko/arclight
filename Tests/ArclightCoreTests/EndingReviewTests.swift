import Testing

@testable import ArclightCore

struct EndingReviewTests {
    @Test func samplesBothSidesOfTheCollapseAndKeepsTheLastFrame() throws {
        var node = Node(id: "surface", type: "shape", props: [:])
        node.end = 11.7
        var scene = Scene(id: "film", duration: 15, nodes: [node])
        scene.markers = [.init(name: "cut", t: 11.7), .init(name: "restart", t: 12.15)]
        let t = DirectorReview.evidenceTimes(scene: scene, fps: 30)
        #expect(t.contains { abs($0 - 11.6) < 0.001 })
        #expect(t.contains { abs($0 - 11.8) < 0.001 })
        #expect(t.last == DirectorReview.sampleTimes(duration: 15, fps: 30).last)
        #expect(t.filter { $0 <= 3 }.count >= 5)
        #expect(t.contains { abs($0 - 12.3) < 0.001 })
        #expect(t.count <= ContactSheet.maxFrames)
    }

    @Test func tiedMarkersShowTheBreakWhenTheReturnAlreadyHasAFrame() {
        var scene = Scene(id: "film", duration: 15)
        scene.markers = [.init(name: "break", t: 11.7), .init(name: "return", t: 12.15)]
        for fps in [24.0, 30, 60] {
            let times = DirectorReview.evidenceTimes(scene: scene, fps: fps)
            #expect(times.contains { (11.5..<11.7).contains($0) })
            #expect(times.contains { (11.7..<12.15).contains($0) })
            #expect(times.contains { (12.15...12.4).contains($0) })
            #expect(times.count <= ContactSheet.maxFrames)
            scene.markers?.reverse()
        }
    }

    @Test func unmarkedTakeShowsTheIsolatedContactAndRetainsTheFade() {
        var scene = Scene(id: "film", duration: 15)
        var cue = AudioRef(src: "tap.wav")
        cue.role = "sfx"
        cue.offset = 10.55
        var muted = cue
        muted.offset = 11.0
        muted.mute = true
        scene.sounds = [cue, muted]
        let times = DirectorReview.evidenceTimes(scene: scene, fps: 30)
        #expect(times.contains { abs($0 - 10.55) <= 1 / 60.0 + 0.001 })
        #expect(!times.contains(11))
        #expect(times.contains { $0 > 14 && $0 < 14.5 })
        #expect(times.filter { $0 <= 3 }.count >= 5)
        #expect(times.count <= ContactSheet.maxFrames)
        #expect(times == times.sorted())
    }

    @Test func samplesMatchExportedFramesIncludingPartialLastFrame() {
        for fps in [1.0, 12, 23.976, 24, 29.97, 30, 60] {
            for duration in [0.01, 0.051, 0.099, 1.21, 3.001, 3.7, 9.01, 15.0] {
                var scene = Scene(id: "clip", duration: duration)
                scene.markers = [.init(name: "turn", t: duration * 0.83)]
                let times = DirectorReview.evidenceTimes(scene: scene, fps: fps)
                let frameCount = ProjectTimeline(scenes: [scene], fps: fps).counts[0]
                #expect(times.last == Double(frameCount - 1) / fps)
                #expect(times.allSatisfy { abs($0 * fps - ($0 * fps).rounded()) < 1e-8 })
                let repair = DirectorReview.repairTimes(duration: duration, fps: fps, at: duration)
                #expect(repair.last == times.last)
                #expect(repair.count == min(7, frameCount))
                #expect(repair.allSatisfy { abs($0 * fps - ($0 * fps).rounded()) < 1e-8 })
                #expect(times.count <= frameCount)
                #expect(zip(times, times.dropFirst()).allSatisfy { $0 < $1 })
            }
        }
    }

    @Test func endingSamplesStayBoundedAndOrdered() {
        for d in [0.1, 2.99, 3.1, 4.2, 8, 15, 33, 120] {
            for fps in [1.0, 12, 23.976, 30, 60] {
                var scene = Scene(id: "film", duration: d)
                for markers in [[], [Marker(name: "last", t: d * 0.9)]] {
                    scene.markers = markers
                    let times = DirectorReview.evidenceTimes(scene: scene, fps: fps)
                    #expect(times.count <= ContactSheet.maxFrames)
                    #expect(times.allSatisfy { $0 >= 0 && $0 < d })
                    #expect(zip(times, times.dropFirst()).allSatisfy { $0 < $1 })
                }
            }
        }
    }
}
