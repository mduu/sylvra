import Foundation
import SylvraCore

/// Where posting the rating comment of a pull request stands.
public struct RatingPost: Equatable, Sendable {
    public enum State: Equatable, Sendable {
        /// A review just finished: the inspector asks whether to post its rating.
        case offered
        case posting
        case posted(URL?)
        case failed(String)
    }

    public var states: [PullRequestID: State] = [:]

    public init() {}
}

/// The rating and knowledge as a comment on the pull request: offered after each review, posted on a click — or
/// right away on the user's own pull requests when they chose so and the change meets their bar. Never posted on
/// someone else's pull request without a click.
extension AIReviewModel {
    /// The rating comment of the pull request's review, or `nil` when there's nothing to post or no way to.
    public func ratingComment(for id: PullRequestID) -> String? {
        // The team may have turned the rating comment off for its repository.
        guard publishRating != nil, let result = results[id], result.team?.ratingComment != .off else { return nil }
        return AIReviewRatingComment.markdown(result, models: settings(for: id).models)
    }

    /// Whether the review meets the user's bar; findings they marked done or dismissed don't count.
    public func readiness(for id: PullRequestID) -> PostReadiness? {
        guard let result = results[id] else { return nil }
        let settled = Set(result.findings.map(\.id).filter { findingStatuses[$0] != nil })
        let bar = result.team?.bar(personal: readinessBar) ?? readinessBar
        return PostReadiness(result, bar: bar, settled: settled, isTeamBar: bar != readinessBar)
    }

    /// Whether the user may choose to post automatically on their own pull requests here: not where the team
    /// asks for a click each time. A team can't post in someone's name: turning it on stays the user's choice.
    public func allowsAutomaticRating(for id: PullRequestID) -> Bool {
        results[id]?.team?.ratingComment != .ask
    }

    func offerRating(for id: PullRequestID) async {
        guard ratingComment(for: id) != nil else { return }
        // Below the bar the author keeps working: the offer stays, with what's missing.
        if postsRatingOnOwnPullRequests, allowsAutomaticRating(for: id), isOwnPullRequest(id),
            readiness(for: id)?.isReady == true
        {
            await postRating(for: id)
        } else {
            ratingPost.states[id] = .offered
        }
    }

    /// Posts (or updates) the rating comment — an explicit user action, or the user's choice for their own
    /// pull requests. `always` also turns on posting automatically on the user's own pull requests.
    public func postRating(for id: PullRequestID, always: Bool = false) async {
        if always { postsRatingOnOwnPullRequests = true }
        guard let publishRating, let body = ratingComment(for: id) else { return }
        ratingPost.states[id] = .posting
        do {
            ratingPost.states[id] = .posted(try await publishRating(id, body))
        } catch {
            ratingPost.states[id] = .failed(error.localizedDescription)
        }
    }

    /// *Not now*: the offer goes away; posting stays possible from the inspector.
    public func dismissRatingOffer(for id: PullRequestID) {
        if ratingPost.states[id] == .offered { ratingPost.states[id] = nil }
    }
}
