import Foundation
import SylvraCore

/// Hints for the reviewers of a pull request ("Could this be done with fewer changed files?"): each gets extra
/// attention and an answer. Kept per pull request for every run of it until the reviewer removes them.
extension AIReviewModel {
    static let hintsKey = "aiReview.hints"

    public func hints(for id: PullRequestID) -> [String] {
        hintsByPullRequest[id.description] ?? []
    }

    /// Saves the hints (one per entry; empty and repeated ones dropped). No hints: the pull request is reviewed
    /// as usual.
    public func setHints(_ hints: [String], for id: PullRequestID) {
        var cleaned: [String] = []
        for hint in hints.map({ $0.trimmingCharacters(in: .whitespacesAndNewlines) })
        where !hint.isEmpty && !cleaned.contains(hint) {
            cleaned.append(hint)
        }
        hintsByPullRequest[id.description] = cleaned.isEmpty ? nil : cleaned
    }

    /// Opens the change visuals large for the pull request once its review drew them (screenshots).
    public func openVisuals(for id: PullRequestID, page: String = "") {
        openingVisualsFor = id
        openingVisualsPage = page
    }

    /// Opens the hints sheet for the pull request.
    public func editHints(for id: PullRequestID) {
        editingHintsFor = id
    }
}
