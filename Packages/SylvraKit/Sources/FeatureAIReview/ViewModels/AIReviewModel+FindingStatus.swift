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

    /// How many of the review's findings are handled, of all (late small finds count once handled).
    public func findingProgress(for id: PullRequestID?) -> (settled: Int, total: Int) {
        guard let id, let findings = results[id]?.findings else { return (0, 0) }
        let counted = findings.filter { !isQuiet($0) }
        return (counted.filter { findingStatuses[$0.id] != nil }.count, counted.count)
    }

    /// A late small find still to do: listed collapsed and only tinted in the diff (see `PreviousRound`).
    public func isQuiet(_ finding: ReviewFinding) -> Bool {
        finding.isLateSmallFind && findingStatuses[finding.id] == nil
    }

    /// The late small finds still to do, in the review's order.
    public func quietFindings(for id: PullRequestID?) -> [ReviewFinding] {
        guard let id else { return [] }
        return (results[id]?.findings ?? []).filter(isQuiet)
    }

    /// Another round would hardly find more than small points: the review calls it good or excellent, all its
    /// agents answered, it is about the current commit, and no critical or major finding is still to do.
    public func isReadyToMerge(_ id: PullRequestID?) -> Bool {
        guard let id, let result = results[id], let level = result.mergeability?.level,
            level == .excellent || level == .good, result.isIncomplete != true, !isOutdated(id)
        else { return false }
        return !visibleFindings(for: id).contains { $0.severity <= .major }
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

// MARK: Findings

extension AIReviewModel {
    /// Selects the next / previous finding (`J` / `K`) and returns it.
    @discardableResult
    public func selectFinding(offset: Int, for id: PullRequestID?) -> ReviewFinding? {
        let findings = visibleFindings(for: id)
        guard !findings.isEmpty else { return nil }
        let current = findings.firstIndex { $0.id == selectedFindingID } ?? (offset > 0 ? -1 : findings.count)
        let finding = findings[min(max(current + offset, 0), findings.count - 1)]
        showFinding(finding.id)
        return finding
    }

    /// Anchored, not dismissed findings — done ones included (for the diff).
    public func findings(for id: PullRequestID?) -> [ReviewFinding] {
        listedFindings(for: id).filter(\.isAnchored)
    }

    public func findings(in path: String, for id: PullRequestID?) -> [ReviewFinding] {
        listedFindings(for: id).filter { $0.path == path && $0.isAnchored }
    }
}
