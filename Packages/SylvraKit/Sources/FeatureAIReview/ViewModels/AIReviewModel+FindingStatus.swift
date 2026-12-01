import Foundation
import SylvraCore

/// What the reviewer made of a finding: handled it (looked at it, turned it into a comment, had it fixed), or
/// found it not worth acting on.
public enum FindingStatus: String, Codable, Sendable {
    case done
    case dismissed
}

extension AIReviewModel {
    static let findingStatusesKey = "aiReview.findingStatuses"

    /// Checks a finding off: it stays in the list and the diff, small, to come back to.
    /// The card folds up to its one-line form.
    public func markDone(_ finding: ReviewFinding) {
        markDone(findingID: finding.id)
    }

    /// Checks off the finding with this ID, if a review still has it (e.g. its comment was posted).
    public func markDone(findingID: UUID) {
        guard results.values.contains(where: { $0.findings.contains { $0.id == findingID } }) else { return }
        findingStatuses[findingID] = .done
        if selectedFindingID == findingID { selectedFindingID = nil }
    }

    /// Not worth acting on (wrong, irrelevant): it leaves the list and the diff, listed under *Dismissed*.
    public func dismiss(_ finding: ReviewFinding) {
        findingStatuses[finding.id] = .dismissed
        if selectedFindingID == finding.id { selectedFindingID = nil }
    }

    /// The finding is checked off as done.
    public func isDone(_ finding: ReviewFinding) -> Bool {
        findingStatuses[finding.id] == .done
    }

    /// Open and done findings in the review's order: the list and the diff (dismissed ones are left out).
    public func listedFindings(for id: PullRequestID?) -> [ReviewFinding] {
        guard let id else { return [] }
        return (results[id]?.findings ?? []).filter { findingStatuses[$0.id] != .dismissed }
    }

    /// The dismissed findings, in the review's order.
    public func dismissedFindings(for id: PullRequestID?) -> [ReviewFinding] {
        guard let id else { return [] }
        return (results[id]?.findings ?? []).filter { findingStatuses[$0.id] == .dismissed }
    }

    /// Puts a done or dismissed finding back on the to-do list.
    public func reopen(_ finding: ReviewFinding) {
        findingStatuses[finding.id] = nil
    }

    /// How many of the review's findings are handled, of all.
    public func findingProgress(for id: PullRequestID?) -> (settled: Int, total: Int) {
        guard let id, let findings = results[id]?.findings else { return (0, 0) }
        return (findings.filter { findingStatuses[$0.id] != nil }.count, findings.count)
    }

    func saveFindingStatuses() {
        save(
            Dictionary(uniqueKeysWithValues: findingStatuses.map { ($0.key.uuidString, $0.value) }),
            key: Self.findingStatusesKey)
    }

    /// The saved statuses of findings that still exist (a new review replaces its pull request's findings).
    static func loadFindingStatuses(
        from defaults: UserDefaults, keeping results: [PullRequestID: ReviewResult]
    ) -> [UUID: FindingStatus] {
        let saved = load([String: FindingStatus].self, key: findingStatusesKey, from: defaults) ?? [:]
        let existing = Set(results.values.flatMap(\.findings).map(\.id))
        return Dictionary(
            uniqueKeysWithValues: saved.compactMap { key, status in
                UUID(uuidString: key).flatMap { existing.contains($0) ? ($0, status) : nil }
            })
    }
}
