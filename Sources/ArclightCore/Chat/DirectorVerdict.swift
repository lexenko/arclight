public struct DirectorVerdict: Codable, Equatable, Sendable {
    public struct ColdRead: Codable, Equatable, Sendable {
        public var first3s: String
        public var expectation: String
        public var textCarried: Bool
        public var evidence: String

        public init(first3s: String, expectation: String, textCarried: Bool, evidence: String) {
            self.first3s = first3s
            self.expectation = expectation
            self.textCarried = textCarried
            self.evidence = evidence
        }
    }

    public struct Check: Codable, Equatable, Sendable {
        public var pass: Bool
        public var score: Int
        public var evidence: String

        public init(pass: Bool, score: Int, evidence: String) {
            self.pass = pass
            self.score = score
            self.evidence = evidence
        }
    }

    public struct Checks: Codable, Equatable, Sendable {
        public var intent: Check
        public var worldLighting: Check
        public var clarity: Check
        public var avArc: Check
        public var music: Check
        public var register: Check

        public init(
            intent: Check, worldLighting: Check, clarity: Check, avArc: Check, music: Check, register: Check
        ) {
            self.intent = intent
            self.worldLighting = worldLighting
            self.clarity = clarity
            self.avArc = avArc
            self.music = music
            self.register = register
        }

        /// The wire schema and the order of reported failures follow the same keys.
        enum CodingKeys: String, CodingKey, CaseIterable {
            case intent, worldLighting, clarity, avArc, music, register
        }

        subscript(key: CodingKeys) -> Check {
            switch key {
            case .intent: return intent
            case .worldLighting: return worldLighting
            case .clarity: return clarity
            case .avArc: return avArc
            case .music: return music
            case .register: return register
            }
        }
    }

    public struct PromiseCheck: Codable, Equatable, Sendable {
        public var ask: String
        public var status: String
        public var evidence: String

        public init(ask: String, status: String, evidence: String) {
            self.ask = ask
            self.status = status
            self.evidence = evidence
        }
    }

    public struct Finding: Codable, Equatable, Sendable {
        public var priority: Int
        public var at: Double
        public var problem: String
        public var fix: String

        public init(priority: Int, at: Double, problem: String, fix: String) {
            self.priority = priority
            self.at = at
            self.problem = problem
            self.fix = fix
        }
    }

    public var audioEvidence: String
    public var coldRead: ColdRead
    public var checks: Checks
    public var promises: [PromiseCheck]
    public var verdict: String
    public var findings: [Finding]

    public init(
        audioEvidence: String, coldRead: ColdRead, checks: Checks, promises: [PromiseCheck],
        verdict: String, findings: [Finding]
    ) {
        self.audioEvidence = audioEvidence
        self.coldRead = coldRead
        self.checks = checks
        self.promises = promises
        self.verdict = verdict
        self.findings = findings
    }
}
