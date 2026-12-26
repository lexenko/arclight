import Foundation

public enum GenreRegister: String, Codable, CaseIterable, Sendable {
    case essay
    case cinematic
    case conceptual
    case dataChart
    case productPromo

    public var label: String {
        switch self {
        case .essay: return "essay"
        case .cinematic: return "cinematic story"
        case .conceptual: return "conceptual"
        case .dataChart: return "data/chart"
        case .productPromo: return "product promo"
        }
    }

    /// Essay, cinematic and conceptual open briefs expect a composed or matched score unless silence is explicit.
    public var defaultsToScore: Bool {
        switch self {
        case .essay, .cinematic, .conceptual: return true
        case .dataChart, .productPromo: return false
        }
    }

    /// Data charts and product promos rely on functional text (values, axis labels, CTA) rather than narrative captions.
    public var expectsFunctionalText: Bool {
        switch self {
        case .dataChart, .productPromo: return true
        case .essay, .cinematic, .conceptual: return false
        }
    }

    public var audioPolicy: String {
        switch self {
        case .essay, .cinematic, .conceptual:
            return
                "Open dramatic brief: expects a composed or matched music score that fits the action unless the maker asks for silence or only environmental sound."
        case .dataChart:
            return
                "Data/chart register: restraint is the score. Clean pulse/click/tonal bed or crisp silence is valid; never demand dark orchestral drama."
        case .productPromo:
            return
                "Product promo register: match the product's design and energy; rhythmic/motif identity is expected when energy or polish is asked; never force dark trailer drama."
        }
    }
}

extension BriefPromise {
    /// Order breaks ties. A brief without a matching signal is cinematic.
    private static let registerSignals: [(GenreRegister, [(String, Int)])] = [
        (
            .dataChart,
            [
                ("bar chart", 4), ("line chart", 4), ("pie chart", 4), ("area chart", 4), ("data viz", 4),
                ("data visualization", 4), ("infographic", 3), ("chart", 3), ("graph", 2), ("histogram", 3),
                ("dashboard", 3), ("revenue", 2), ("quarterly", 2), ("yoy", 2), ("kpi", 2), ("metrics", 2),
                ("statistics", 2), ("percentage", 1), ("ranking", 2), ("leaderboard", 2), ("spreadsheet", 2),
                ("q1", 1), ("q2", 1), ("q3", 1), ("q4", 1), ("growth rate", 2), ("axis", 2),
            ]
        ),
        (
            .productPromo,
            [
                ("landing page", 4), ("product promo", 4), ("product launch", 4), ("launch video", 4),
                ("app promo", 4), ("feature demo", 3), ("product demo", 3), ("brand video", 3), ("commercial", 3),
                ("sell me", 2), ("advertisement", 3), ("ad for", 3),
                ("https://", 3), ("http://", 3), ("saas", 3), ("call to action", 2), ("cta", 2),
                ("sign up", 2), ("waitlist", 2), ("pricing", 2), ("startup", 2), ("promo", 3), ("walkthrough", 2),
            ]
        ),
        (
            .essay,
            [
                ("video essay", 4), ("philosophical", 3), ("philosophy", 3), ("existential", 3), ("essay", 3),
                ("moral of the story", 3), ("thesis", 2), ("meditation on", 2), ("reflection on", 2),
                ("commentary", 2), ("human nature", 2), ("meaning of", 2), ("how do you know", 2), ("why do we", 2),
            ]
        ),
        (
            .conceptual,
            [
                ("singularity", 4), ("thought experiment", 3), ("conceptual", 3), ("concept piece", 3),
                ("paradox", 3), ("entropy", 3), ("quantum", 3), ("consciousness", 2), ("emergence", 2),
                ("simulation", 2), ("relativity", 2), ("infinity", 2), ("algorithm", 2), ("abstract", 2),
                ("metaphor", 1),
            ]
        ),
        (
            .cinematic,
            [
                ("short film", 3), ("cinematic", 2), ("prologue", 3), ("trailer", 2), ("noir", 3),
                ("thriller", 3), ("dramatic", 2), ("moody", 2), ("atmospheric", 2), ("story", 2),
                ("film", 2), ("character", 2), ("opening", 1),
            ]
        ),
    ]

    public static func classifyRegister(_ text: String) -> GenreRegister {
        let lower = text.lowercased()
        var best: GenreRegister = .cinematic
        var bestScore = 0
        for (register, signals) in registerSignals {
            var score = 0
            for (phrase, weight) in signals where containsWordPhrase(lower, phrase) {
                score += weight
            }
            if score > bestScore {
                best = register
                bestScore = score
            }
        }
        return best
    }
}
