import Foundation

/// How good a change must be before its rating is worth posting for the human reviewers: below it, the author
/// keeps working. Risk is no part of it: it says how carefully to review, and doesn't go down by working on.
public enum ReadinessBar: String, Codable, Sendable, CaseIterable {
    case lenient, standard, strict
    case veryStrict = "very-strict"

    public static let `default` = ReadinessBar.strict
    /// Where the bar is stored (also read by the `sylvra` command line tool).
    public static let key = "aiReview.readinessBar"

    /// The bar saved in the settings (the default when none was chosen).
    public static func saved(in defaults: UserDefaults) -> ReadinessBar {
        defaults.string(forKey: key).flatMap(ReadinessBar.init(rawValue:)) ?? .default
    }

    var minimumOverall: Mergeability {
        switch self {
        case .lenient: .acceptable
        case .standard, .strict: .good
        case .veryStrict: .excellent
        }
    }

    var maximumSlop: SlopLevel {
        switch self {
        case .lenient, .standard: .some
        case .strict, .veryStrict: .none
        }
    }

    /// Open findings of these severities keep the change below the bar.
    var blockingSeverities: [FindingSeverity] {
        switch self {
        case .lenient: [.critical]
        case .standard, .strict: [.critical, .major]
        case .veryStrict: [.critical, .major, .minor]
        }
    }

    public var label: String {
        switch self {
        case .lenient: "Lenient"
        case .standard: "Standard"
        case .strict: "Strict"
        case .veryStrict: "Very strict"
        }
    }

    /// A finding below the blocking severities that blocks anyway, by its impact and likelihood (never for the
    /// lenient and standard bars).
    func weighsTooMuch(_ finding: ReviewFinding) -> Bool {
        switch self {
        case .lenient, .standard: false
        case .strict: finding.isImportantByRisk
        case .veryStrict: finding.isNotableByRisk
        }
    }

    /// What the bar asks for, in one line.
    public var requirements: String {
        let severities = blockingSeverities.map(\.rawValue).joined(separator: ", ")
        let base = "Overall \(minimumOverall.label) or better, slop \(slopRequirement), no open \(severities) findings"
        switch self {
        case .lenient, .standard: return base
        case .strict: return base + ", nor minor ones with high impact"
        case .veryStrict: return base + ", nor nits with medium or high impact"
        }
    }

    /// `none`, or `some or less`.
    var slopRequirement: String { maximumSlop == .none ? "none" : "\(maximumSlop.rawValue) or less" }
}

/// Whether a review meets the bar for posting its rating, and what keeps it below.
public struct PostReadiness: Equatable, Sendable {
    public let bar: ReadinessBar
    /// The bar comes from the repository's team settings (stricter than the user's).
    public let isTeamBar: Bool
    /// What keeps the change below the bar, one short phrase each; empty when it meets it.
    public let gaps: [String]

    public var isReady: Bool { gaps.isEmpty }

    /// - Parameter settled: findings the reviewer marked done or dismissed: they no longer count.
    public init(_ result: ReviewResult, bar: ReadinessBar, settled: Set<UUID> = [], isTeamBar: Bool = false) {
        self.bar = bar
        self.isTeamBar = isTeamBar
        var gaps: [String] = []
        if let overall = result.mergeability?.level {
            if overall < bar.minimumOverall {
                gaps.append("overall \(overall.label) (needs \(bar.minimumOverall.label) or better)")
            }
        } else {
            gaps.append("no overall rating")
        }
        if let slop = result.slop?.level, slop > bar.maximumSlop {
            gaps.append("slop \(slop.rawValue) (needs \(bar.slopRequirement))")
        }
        // What an earlier round dismissed doesn't count, should a reviewer report it again.
        let dismissed = Set(result.settledEarlier.filter { $0.status == .dismissed }.map(\.finding.settlingKey))
        let open = result.findings.filter { !settled.contains($0.id) && !dismissed.contains($0.settlingKey) }
        for severity in bar.blockingSeverities {
            let count = open.filter { $0.severity == severity }.count
            if count > 0 { gaps.append("\(count) \(severity.rawValue) finding\(count == 1 ? "" : "s")") }
        }
        // Small by severity, but weighty by impact and likelihood.
        for severity in [FindingSeverity.minor, .nit] where !bar.blockingSeverities.contains(severity) {
            let count = open.filter { $0.severity == severity && bar.weighsTooMuch($0) }.count
            if count > 0 {
                gaps.append("\(count) \(severity.rawValue) finding\(count == 1 ? "" : "s") with high impact")
            }
        }
        if result.isIncomplete == true { gaps.append("some agents failed: parts weren't reviewed") }
        self.gaps = gaps
    }

    /// `Ready to post (strict bar)` or `Not ready yet (strict bar): 2 major findings, slop some (needs none)`.
    public var line: String {
        let bar = "\(isTeamBar ? "team's " : "")\(bar.label.lowercased()) bar"
        return isReady ? "Ready to post (\(bar))" : "Not ready yet (\(bar)): " + gaps.joined(separator: ", ")
    }
}
