import Foundation

/// What a review found, as far as follow-ups need it. Built by the composition (the app, the command line tool)
/// from the AI review's result: this slice doesn't know the review's types.
public struct ReviewEvidence: Hashable, Sendable {
    public struct Item: Hashable, Sendable {
        public let title: String
        public var detail: String
        /// `path:line`.
        public var location: String?
        /// `critical`, `major`, `minor` or `nit` (findings only).
        public var severity: String?

        public init(title: String, detail: String = "", location: String? = nil, severity: String? = nil) {
            self.title = title
            self.detail = detail
            self.location = location
            self.severity = severity
        }
    }

    /// The pull request or change, e.g. `acme/billing#1234 — Add invoice export`.
    public var change: String?
    public var findings: [Item]
    public var violatedPatterns: [Item]
    /// Points about the change as a whole ("too scattered").
    public var wholeChange: [Item]
    public var slopSigns: [Item]

    public init(
        change: String? = nil, findings: [Item] = [], violatedPatterns: [Item] = [], wholeChange: [Item] = [],
        slopSigns: [Item] = []
    ) {
        self.change = change
        self.findings = findings
        self.violatedPatterns = violatedPatterns
        self.wholeChange = wholeChange
        self.slopSigns = slopSigns
    }

    public var isEmpty: Bool {
        findings.isEmpty && violatedPatterns.isEmpty && wholeChange.isEmpty && slopSigns.isEmpty
    }

    /// A review like this is worth a root-cause pass without being asked: a severe finding or a broken pattern.
    public var warrantsFollowUps: Bool {
        !violatedPatterns.isEmpty || findings.contains { $0.severity == "critical" || $0.severity == "major" }
    }

    /// The points in the order the prompt numbers them (E1, E2, …).
    public var numbered: [FollowUpEvidence] {
        findings.map {
            FollowUpEvidence(source: .finding, title: $0.title, location: $0.location, severity: $0.severity)
        }
            + violatedPatterns.map { FollowUpEvidence(source: .pattern, title: $0.title, location: $0.location) }
            + wholeChange.map { FollowUpEvidence(source: .wholeChange, title: $0.title) }
            + slopSigns.map { FollowUpEvidence(source: .slop, title: $0.title, location: $0.location) }
    }

    /// The details in the same order as `numbered`.
    var details: [String] {
        (findings + violatedPatterns + wholeChange + slopSigns).map(\.detail)
    }
}
