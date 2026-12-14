import Foundation

/// Whether the pull request can be merged as it is — its quality, independent of how risky merging is.
public enum Mergeability: String, Codable, Sendable, CaseIterable, Comparable {
    // Worst first: with several shards or models the lowest rating wins.
    case notMergeable, acceptable, good, excellent

    var rank: Int { Self.allCases.firstIndex(of: self) ?? 0 }
    public static func < (lhs: Self, rhs: Self) -> Bool { lhs.rank < rhs.rank }
}

/// The review's merge verdict with its main reasons (the blockers when not mergeable).
public struct MergeabilityAssessment: Hashable, Sendable, Codable {
    public var level: Mergeability
    public var reasons: [String]

    public init(level: Mergeability, reasons: [String] = []) {
        self.level = level
        self.reasons = reasons
    }
}

/// How many signs of unreviewed, low-effort code ("slop") the change shows — whoever or whatever wrote it.
public enum SlopLevel: String, Codable, Sendable, CaseIterable, Comparable {
    case none, some, many

    var rank: Int { Self.allCases.firstIndex(of: self) ?? 0 }
    public static func < (lhs: Self, rhs: Self) -> Bool { lhs.rank < rhs.rank }
}

/// One sign of slop with the places that show it.
public struct SlopSign: Hashable, Sendable, Codable {
    public let title: String
    public let rationale: String
    public var evidence: [CodeLocationText]
    /// A review comment the reviewer can start from (the model's; `nil` in older results).
    public var comment: String?

    public init(title: String, rationale: String, evidence: [CodeLocationText] = [], comment: String? = nil) {
        self.title = title
        self.rationale = rationale
        self.evidence = evidence
        self.comment = comment
    }

    /// The comment to start from: the model's, else the sign and why.
    public var commentBody: String {
        if let comment = comment?.trimmingCharacters(in: .whitespacesAndNewlines), !comment.isEmpty { return comment }
        return rationale.isEmpty ? title : "\(title): \(rationale)"
    }
}

/// Signs of slop: tells how much careful human review is worth before the author cleans up.
public struct SlopAssessment: Hashable, Sendable, Codable {
    public var level: SlopLevel
    public var signs: [SlopSign]

    public init(level: SlopLevel, signs: [SlopSign] = []) {
        self.level = level
        self.signs = signs
    }

    /// Worth sending the findings back to the author before reviewing in depth.
    public var suggestsSendingBack: Bool { level == .many }
}

/// How well the pull request's description matches the change: the author's claims, checked against the diff.
/// A thin or missing description doesn't lower the mergeability.
public enum DescriptionFit: String, Codable, Sendable, CaseIterable, Comparable {
    /// Describes the change as it is.
    case matches
    /// True, but leaves out something a reviewer needs (a behavior change, a risk, a migration).
    case incomplete
    /// Claims what the diff doesn't do (any more), or contradicts it.
    case outdated
    /// Empty, or only an unfilled template.
    case missing

    var rank: Int { Self.allCases.firstIndex(of: self) ?? 0 }
    public static func < (lhs: Self, rhs: Self) -> Bool { lhs.rank < rhs.rank }

    /// In copied text and the `sylvra` tool's output (English, like the other ratings there).
    var label: String {
        switch self {
        case .matches: "matches the change"
        case .incomplete: "incomplete"
        case .outdated: "outdated or contradicts the diff"
        case .missing: "missing"
        }
    }
}

public struct DescriptionAssessment: Hashable, Sendable, Codable {
    public var fit: DescriptionFit
    public var reason: String

    public init(fit: DescriptionFit, reason: String = "") {
        self.fit = fit
        self.reason = reason
    }
}

/// Whether a change is worth remembering — for the team's knowledge of the system, independent of its risk.
/// Only two kinds count: domain knowledge and fundamental technical changes (`TakeawayKind`).
public enum KnowledgeLevel: String, Codable, Sendable, CaseIterable, Comparable {
    // Least first: with several shards or models the highest rating wins.
    /// Nothing to remember, however risky: cleanups, fixes without new rules, upkeep, tests only.
    case routine
    /// A small detail of the domain or the technical foundation (a default, a limit, an edge case).
    case minor
    /// New or changed domain knowledge (business rules, logic) or a fundamental technical change.
    case notable

    var rank: Int { Self.allCases.firstIndex(of: self) ?? 0 }
    public static func < (lhs: Self, rhs: Self) -> Bool { lhs.rank < rhs.rank }
}

/// What kind of knowledge a takeaway is.
public enum TakeawayKind: String, Codable, Sendable, CaseIterable {
    /// What the system does for the business: rules, logic, calculations, processes, terms.
    case domain
    /// How the system is built: architecture, patterns, data model, interfaces, security, operations.
    case technical
}

/// One thing to remember about a change, one plain sentence.
public struct Takeaway: Hashable, Sendable, Codable, ExpressibleByStringLiteral {
    /// `nil` for reviews from before the kinds.
    public var kind: TakeawayKind?
    public var text: String

    public init(_ text: String, kind: TakeawayKind? = nil) {
        self.text = text
        self.kind = kind
    }

    public init(stringLiteral value: String) {
        self.init(value)
    }

    /// Reads `{"kind","text"}` and — from older reviews and agents — a plain string.
    public init(from decoder: any Decoder) throws {
        if let text = try? decoder.singleValueContainer().decode(String.self) {
            self.init(text)
            return
        }
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            try container.decode(String.self, forKey: .text),
            kind: try? container.decodeIfPresent(TakeawayKind.self, forKey: .kind))
    }
}

/// Whether to remember the change, and what exactly: the takeaways someone who didn't review it should know.
public struct KnowledgeAssessment: Hashable, Sendable, Codable {
    public var level: KnowledgeLevel
    /// What to remember, one sentence each (empty for routine changes).
    public var takeaways: [Takeaway]

    public init(level: KnowledgeLevel, takeaways: [Takeaway] = []) {
        self.level = level
        self.takeaways = takeaways
    }

    /// Takeaways shown at most: what to remember stays short.
    public static let maxTakeaways = 4
}
