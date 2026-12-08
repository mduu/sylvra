import Foundation

/// How much a finding weighs by its impact and likelihood, beyond its severity: reviewers sometimes call a point
/// minor that would hurt badly if it happens. Such a minor is listed right after the majors and counts for the bar.
extension ReviewFinding {
    /// High impact at medium or high likelihood, or medium impact at high likelihood.
    public var isImportantByRisk: Bool {
        guard let impact, let likelihood else { return false }
        return (impact == .high && likelihood >= .medium) || (impact == .medium && likelihood == .high)
    }

    /// Also medium impact at medium likelihood (the very strict bar).
    var isNotableByRisk: Bool {
        isImportantByRisk || (impact == .medium && likelihood == .medium)
    }

    /// A minor (or nit) that weighs like more by its impact and likelihood.
    public var isImportantMinor: Bool { severity >= .minor && isImportantByRisk }

    /// Position in the findings list: critical, major, important minors, the other minors, nits.
    var listRank: Int {
        switch severity {
        case .critical: 0
        case .major: 1
        case .minor, .nit: isImportantMinor ? 2 : (severity == .minor ? 3 : 4)
        }
    }

    /// Most important first, then by file and line.
    public static func listOrder(_ lhs: ReviewFinding, _ rhs: ReviewFinding) -> Bool {
        (lhs.listRank, lhs.path, lhs.startLine) < (rhs.listRank, rhs.path, rhs.startLine)
    }
}
