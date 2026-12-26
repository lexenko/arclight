import Testing

@testable import ArclightCore

struct SoundSyncMatchingTests {
    private func match(_ times: [Double], _ attacks: [Double], tolerance: Double = 0.1) -> SoundSyncReport {
        SoundSyncMeasure.match(
            SoundSync(times: times, ids: ["tap"], toleranceMs: tolerance * 1000),
            attacks: attacks, window: 0...1)
    }

    @Test func keepsEarlierPairWhenDistanceAndCountTie() {
        let result = match([0.25, 0.75], [0.2, 0.3, 0.7, 0.8])
        #expect(result.contacts.map(\.attack) == [0.2, 0.7])
        #expect(result.extraAttacks == [0.3, 0.8])
        #expect(match([0.1, 0.3], [0.2]).contacts.map(\.attack) == [0.2, nil])
        #expect(match([0.5], [0.25, 0.75]).contacts.first?.nearestExtraAttack == 0.25)
    }

    @Test func maximizesPairsBeforeMinimizingError() {
        let result = match([0.15, 0.24], [0.06, 0.16])
        #expect(result.contacts.map(\.attack) == [0.06, 0.16])
        #expect(!result.hasProblems)
        let closer = match([0.25], [0.19, 0.26, 0.29])
        #expect(closer.contacts.first?.attack == 0.26)
        #expect(closer.extraAttacks == [0.19, 0.29])
    }

    @Test func allSmallContactSetsMatchTheBestOrderedSubsequences() {
        func subsets(_ times: [Double]) -> [[Double]] {
            (0..<(1 << times.count)).map { mask in
                times.indices.compactMap { mask & (1 << $0) == 0 ? nil : times[$0] }
            }
        }
        let tolerance = 0.09
        for times in subsets([0.05, 0.16, 0.24, 0.38]) {
            for attacks in subsets([0.07, 0.11, 0.25, 0.51]) {
                var pairs = 0
                var cost = 0.0
                for left in subsets(times) {
                    for right in subsets(attacks) where left.count == right.count {
                        let errors = zip(left, right).map { abs($0 - $1) }
                        guard errors.allSatisfy({ $0 <= tolerance + 1e-9 }) else { continue }
                        let total = errors.reduce(0, +)
                        if errors.count > pairs || (errors.count == pairs && total < cost) {
                            pairs = errors.count
                            cost = total
                        }
                    }
                }
                let report = match(times, attacks, tolerance: tolerance)
                let errors = report.contacts.compactMap(\.deltaMs)
                #expect(errors.count == pairs)
                #expect(report.extraAttacks.count + pairs == attacks.count)
                #expect(near(errors.reduce(0) { $0 + abs($1) } / 1000, cost))
            }
        }
    }
}
