import Foundation

extension SoundSyncMeasure {
    private struct Score {
        var pairs = 0
        var error = 0.0

        func improves(_ other: Score) -> Bool {
            pairs != other.pairs ? pairs > other.pairs : error < other.error - 1e-12
        }
    }

    private enum Step: UInt8 { case skipContact, skipAttack, pair }

    /// Match in time order. First maximize the number of pairs, then minimize
    /// total absolute error. On equal scores, keep the earlier assignment.
    static func match(_ request: SoundSync, attacks: [Double], window: ClosedRange<Double>) -> SoundSyncReport {
        let contacts = request.times
        let cols = attacks.count + 1
        // Only the decisions are needed for traceback. Scores need two rows.
        var steps = [Step](repeating: .skipContact, count: (contacts.count + 1) * cols)
        var previous = [Score](repeating: Score(), count: cols)
        var current = previous
        for (i, contact) in contacts.enumerated() {
            for (j, attack) in attacks.enumerated() {
                var best = previous[j + 1]
                var step = Step.skipContact
                if current[j].improves(best) {
                    best = current[j]
                    step = .skipAttack
                }
                let delta = abs(attack - contact)
                if delta <= request.toleranceSeconds + 1e-9 {
                    let pair = Score(pairs: previous[j].pairs + 1, error: previous[j].error + delta)
                    if pair.improves(best) {
                        best = pair
                        step = .pair
                    }
                }
                current[j + 1] = best
                steps[(i + 1) * cols + j + 1] = step
            }
            swap(&current, &previous)
        }
        var i = contacts.count, j = attacks.count
        var assigned = [Double?](repeating: nil, count: i)
        var extras: [Double] = []
        while j > 0 {
            switch i == 0 ? .skipAttack : steps[i * cols + j] {
            case .pair:
                assigned[i - 1] = attacks[j - 1]
                i -= 1
                j -= 1
            case .skipAttack:
                extras.append(attacks[j - 1])
                j -= 1
            case .skipContact:
                i -= 1
            }
        }
        extras.reverse()
        let rows = zip(contacts, assigned).map { contact, attack -> SoundSyncReport.Contact in
            if let attack {
                return .init(time: contact, attack: attack, deltaMs: (attack - contact) * 1000)
            }
            let nearest = extras.min {
                let d0 = abs($0 - contact), d1 = abs($1 - contact)
                return d0 == d1 ? $0 < $1 : d0 < d1
            }
            return .init(
                time: contact, nearestExtraAttack: nearest, nearestExtraDeltaMs: nearest.map { ($0 - contact) * 1000 })
        }
        return SoundSyncReport(
            contacts: rows, attacks: attacks, extraAttacks: extras, ids: request.ids,
            toleranceMs: request.toleranceMs, window: window)
    }
}
