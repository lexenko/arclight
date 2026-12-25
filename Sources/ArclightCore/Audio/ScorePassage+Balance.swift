import Foundation

extension ScorePassage {
    /// Ten short windows distinguish sustained beds from a single loud transient.
    struct Level {
        let db: Double
        let active: Int

        init(_ sum: Stereo) {
            var power = 0.0, active = 0
            for part in 0..<10 {
                let low = sum.count * part / 10, high = sum.count * (part + 1) / 10
                var energy = 0.0
                for i in low..<high {
                    let l = Double(sum.l[i]), r = Double(sum.r[i])
                    energy += l * l + r * r
                }
                if energy > 2e-6 * Double(high - low) { active += 1 }
                power += energy
            }
            self.active = active
            db = power > 0 ? 10 * log10(power / (2 * Double(sum.count))) : -.infinity
        }

        var label: String { db.isFinite ? String(format: "%.0f", db) : "silent" }
    }

    /// Compare the same passage to itself. These are audition cues, never mix targets.
    static func balanceCue(start: Double, score: [Level], effects: [Level]) -> String? {
        guard score.count == effects.count, score.count >= 4 else { return nil }
        var best: (drop: Double, text: String)?
        for i in 1..<score.count {
            guard effects[i - 1].active >= 7, score[i - 1].active >= 7, score[i].active >= 7 else { continue }
            let time = String(format: "%.2f", start + Double(i))
            if effects[i].active <= 1,
                let back = effects.indices.dropFirst(i + 1).first(where: { effects[$0].active >= 5 }),
                (i..<back).allSatisfy({ score[$0].active >= 7 && effects[$0].active <= 1 })
            {
                let end = String(format: "%.2f", start + Double(back))
                return
                    "Foley falls quiet around \(time)–\(end)s while the score continues. Does the picture pause too, or does the return sound like a new source?"
            }
            guard i >= 2, i + 1 < score.count,
                (i - 2...i + 1).allSatisfy({ score[$0].active >= 7 && effects[$0].active >= 7 })
            else { continue }
            let delta = { (j: Int) in effects[j].db - score[j].db }
            guard min(delta(i - 2), delta(i - 1)) - max(delta(i), delta(i + 1)) >= 3 else { continue }
            let drop = (delta(i - 2) + delta(i - 1) - delta(i) - delta(i + 1)) / 2
            guard drop.isFinite, drop >= 7, drop > (best?.drop ?? 0) else { continue }
            best = (
                drop,
                "Around \(time)s Foley recedes by about \(Int(drop.rounded())) dB relative to the score (two-second averages). Can you still follow the movement? Compare with the score muted before changing levels."
            )
        }
        return best?.text
    }
}
