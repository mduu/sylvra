import Foundation

/// How a follow-up keeps a weakness from coming back, in the order follow-ups are offered
/// (see specs/followups.md §3): a deterministic tool beats a rule in prose.
public enum FollowUpPriority: String, Codable, Sendable, CaseIterable, Comparable {
    /// A deterministic tool: lint rule, formatter, type check, test, CI step, architecture rule, hook.
    case gate
    /// The repository has no agent configuration at all.
    case foundation
    /// A rule that is written down already and was broken anyway: check it with a tool.
    case proseToGate
    /// Context for agents where no tool can check: a spec section, a line in the agent configuration.
    case context

    public var rank: Int {
        switch self {
        case .gate: 0
        case .foundation: 1
        case .proseToGate: 2
        case .context: 3
        }
    }

    public static func < (lhs: Self, rhs: Self) -> Bool { lhs.rank < rhs.rank }

    /// A tool decides, not a reader.
    public var isDeterministic: Bool { self == .gate || self == .proseToGate }

    public var kind: FollowUpKind { isDeterministic ? .tooling : .agentSetup }
}

/// The two topics of follow-ups.
public enum FollowUpKind: String, Codable, Sendable {
    case tooling, agentSetup
}

/// How complex a follow-up is to build for a coding agent, not how long a person would take: *low*, one focused
/// change in one pass; *medium*, several files or a new check to wire in, or existing code the new check flags;
/// *high*, a new tool, many existing violations, or decisions the team must make first.
public enum FollowUpComplexity: String, Codable, Sendable, CaseIterable {
    case low, medium, high

    /// Also reads the sizes of earlier versions (`small`, `medium`, `large`).
    public init(from decoder: any Decoder) throws {
        switch try decoder.singleValueContainer().decode(String.self) {
        case "low", "small": self = .low
        case "high", "large": self = .high
        default: self = .medium
        }
    }
}

/// What a follow-up rests on: a point of the review, or a fact about the repository.
public struct FollowUpEvidence: Codable, Hashable, Sendable {
    public enum Source: String, Codable, Sendable {
        case finding, pattern, wholeChange, slop, repository
    }

    public let source: Source
    public let title: String
    /// `path:line` for findings and patterns.
    public var location: String?
    /// The finding's severity (`critical`, `major`, `minor`, `nit`).
    public var severity: String?

    public init(source: Source, title: String, location: String? = nil, severity: String? = nil) {
        self.source = source
        self.title = title
        self.location = location
        self.severity = severity
    }

    /// Strong enough to carry a follow-up from a single pull request.
    public var isStrong: Bool {
        switch source {
        case .finding: severity == "critical" || severity == "major"
        case .pattern: true
        case .wholeChange, .slop, .repository: false
        }
    }
}

/// An improvement to the repository itself, so future pull requests don't show the same weakness
/// (see specs/followups.md). A suggestion: nothing is changed until the user starts it.
public struct FollowUp: Identifiable, Codable, Hashable, Sendable {
    /// Stable across reviews of the same repository (`FollowUp.fingerprint`).
    public let id: String
    public var priority: FollowUpPriority
    public var title: String
    /// Why: which weakness it prevents.
    public var rationale: String
    /// What to change, precise enough for a coding agent.
    public var change: String
    /// The tool that checks ("SwiftLint", "GitHub Actions"); `nil` for context.
    public var tool: String?
    /// Files to change or add, relative to the repository.
    public var files: [String]
    public var complexity: FollowUpComplexity
    public var evidence: [FollowUpEvidence]

    public init(
        id: String, priority: FollowUpPriority, title: String, rationale: String, change: String,
        tool: String? = nil, files: [String] = [], complexity: FollowUpComplexity = .low,
        evidence: [FollowUpEvidence] = []
    ) {
        self.id = id
        self.priority = priority
        self.title = title
        self.rationale = rationale
        self.change = change
        self.tool = tool
        self.files = files
        self.complexity = complexity
        self.evidence = evidence
    }

    enum CodingKeys: String, CodingKey {
        case id, priority, title, rationale, change, tool, files, complexity, evidence
    }

    /// Earlier versions stored the size as `effort`.
    private enum LegacyKeys: String, CodingKey { case effort }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(String.self, forKey: .id)
        priority = try container.decode(FollowUpPriority.self, forKey: .priority)
        title = try container.decode(String.self, forKey: .title)
        rationale = try container.decode(String.self, forKey: .rationale)
        change = try container.decode(String.self, forKey: .change)
        tool = try container.decodeIfPresent(String.self, forKey: .tool)
        files = try container.decode([String].self, forKey: .files)
        complexity =
            try container.decodeIfPresent(FollowUpComplexity.self, forKey: .complexity)
            ?? decoder.container(keyedBy: LegacyKeys.self).decodeIfPresent(FollowUpComplexity.self, forKey: .effort)
            ?? .medium
        evidence = try container.decode([FollowUpEvidence].self, forKey: .evidence)
    }

    public var kind: FollowUpKind { priority.kind }

    /// The identity of a follow-up within a repository: its kind and a short key ("swiftlint-force-unwrapping").
    /// Wording and case of the key don't matter.
    public static func fingerprint(kind: FollowUpKind, key: String) -> String {
        let slug = key.lowercased().map { $0.isLetter || $0.isNumber ? $0 : "-" }
        let collapsed = String(slug).split(separator: "-", omittingEmptySubsequences: true).joined(separator: "-")
        return "\(kind.rawValue):\(collapsed)"
    }

    /// A short name for branches and folders ("force-unwrapping-lint-error"), ASCII only.
    public var slug: String {
        let words = title.lowercased().unicodeScalars.map { scalar -> Character in
            scalar.isASCII && (CharacterSet.alphanumerics.contains(scalar)) ? Character(scalar) : "-"
        }
        let parts = String(words).split(separator: "-", omittingEmptySubsequences: true).prefix(6)
        let slug = parts.joined(separator: "-")
        return slug.isEmpty ? "follow-up" : String(slug.prefix(48))
    }

    /// The name of the follow-up's worktree and branch: the slug plus a short hash of its identity, so two
    /// follow-ups with similar titles never share a worktree or a branch.
    public var buildName: String {
        // FNV-1a: stable across launches (Swift's `hashValue` is not).
        var hash: UInt32 = 2_166_136_261
        for byte in id.utf8 { hash = (hash ^ UInt32(byte)) &* 16_777_619 }
        let suffix = String(hash, radix: 16).leftPadded(to: 8).prefix(6)
        return "\(slug.prefix(40))-\(suffix)"
    }
}

extension String {
    fileprivate func leftPadded(to length: Int) -> String {
        count >= length ? self : String(repeating: "0", count: length - count) + self
    }
}
