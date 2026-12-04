import Foundation
import SylvraCore
import Testing

@testable import FeatureAIReview

/// The rating and knowledge as a pull request comment: posted on a click, automatically only on the user's own
/// pull requests when they chose so.
@MainActor
struct RatingCommentTests {
    private let id = PullRequestID(owner: "acme", repository: "billing", number: 7)

    private var result: ReviewResult {
        var result = ReviewResult(
            summary: "Adds a CSV export.", risk: RiskAssessment(level: .medium, reasons: ["Touches invoicing"]))
        result.mergeability = MergeabilityAssessment(level: .acceptable, reasons: ["Missing tests for rounding"])
        result.slop = SlopAssessment(level: .none, signs: [])
        result.knowledge = KnowledgeAssessment(
            level: .notable,
            takeaways: [
                Takeaway("Invoices round per line.", kind: .domain),
                Takeaway("The export streams rows.", kind: .technical),
            ])
        return result
    }

    @Test func theCommentShowsTheFourRatingsTheirReasonsAndTheKnowledge() throws {
        let comment = try #require(AIReviewRatingComment.markdown(result, models: ["opus"]))
        #expect(comment.hasPrefix(AIReviewRatingComment.marker))
        #expect(comment.contains("### ✨ Sylvra AI review · 🟠 Acceptable"))
        #expect(comment.contains("| 🟠 | **Risk** | Medium |"))
        #expect(comment.contains("| 🟢 | **Slop** | None |"))
        #expect(comment.contains("| 💡 | **Knowledge** | Notable |"))
        #expect(comment.contains("**Risk** — medium\n- Touches invoicing"))
        #expect(comment.contains("**🏛️ Domain**\n- Invoices round per line."))
        #expect(comment.contains("**⚙️ Technical**\n- The export streams rows."))
        #expect(comment.contains("> Adds a CSV export."))
        #expect(AIReviewRatingComment.markdown(ReviewResult(summary: "old")) == nil)
    }

    private func model(own: Bool, automatic: Bool) -> (AIReviewModel, Posted) {
        let model = AIReviewModel(
            engine: ReviewEngine(provider: DemoAgentProvider(delay: .zero)), files: { _ in [] },
            workspace: { _ in nil }, defaults: UserDefaults(suiteName: "rating-\(UUID().uuidString)")!)
        let posted = Posted()
        model.publishRating = { _, body in
            posted.bodies.append(body)
            return URL(string: "https://github.com/acme/billing/pull/7#issuecomment-1")
        }
        model.isOwnPullRequest = { _ in own }
        model.postsRatingOnOwnPullRequests = automatic
        model.restoreForTesting(result, for: id)
        return (model, posted)
    }

    @Test func onSomeoneElsesPullRequestItOnlyOffers() async {
        let (model, posted) = model(own: false, automatic: true)
        await model.offerRating(for: id)
        #expect(model.ratingPost.states[id] == .offered)
        #expect(posted.bodies.isEmpty)
        await model.postRating(for: id)
        #expect(posted.bodies.count == 1)
        #expect(
            model.ratingPost.states[id] == .posted(URL(string: "https://github.com/acme/billing/pull/7#issuecomment-1"))
        )
    }

    @Test func onTheirOwnPullRequestItPostsWhenChosen() async {
        let (model, posted) = model(own: true, automatic: true)
        await model.offerRating(for: id)
        #expect(posted.bodies.count == 1)
        let (asking, none) = self.model(own: true, automatic: false)
        await asking.offerRating(for: id)
        #expect(asking.ratingPost.states[id] == .offered && none.bodies.isEmpty)
        // "Always" in the offer turns it on for the next reviews.
        await asking.postRating(for: id, always: true)
        #expect(asking.postsRatingOnOwnPullRequests)
    }

    @Test func notNowDismissesTheOffer() async {
        let (model, _) = model(own: false, automatic: false)
        await model.offerRating(for: id)
        model.dismissRatingOffer(for: id)
        #expect(model.ratingPost.states[id] == nil)
    }
}

@MainActor
private final class Posted {
    var bodies: [String] = []
}
