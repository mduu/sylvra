import Foundation
import SylvraCore

/// Hints for the reviewers of a pull request ("Could this be done with fewer changed files?"): each gets extra
/// attention and an answer. Kept per pull request for every run of it until the reviewer removes them.
extension AIReviewModel {
    static let hintsKey = "aiReview.hints"

    public func hints(for id: PullRequestID) -> [String] {
        hintsByPullRequest[id.description] ?? []
    }

    /// Saves the hints (one per entry; empty ones dropped). No hints: the pull request is reviewed as usual.
    public func setHints(_ hints: [String], for id: PullRequestID) {
        let cleaned = hints.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
        hintsByPullRequest[id.description] = cleaned.isEmpty ? nil : cleaned
    }

    /// Opens the hints sheet for the pull request.
    public func editHints(for id: PullRequestID) {
        editingHintsFor = id
    }
}
