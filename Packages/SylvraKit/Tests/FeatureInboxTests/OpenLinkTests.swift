import Foundation
import SylvraCore
import Testing

@testable import FeatureInbox

/// Pull request links opened with Sylvra from outside (`open -a Sylvra <link>`).
@MainActor
struct OpenLinkTests {
    @Test func aPullRequestTheInboxDoesNotListIsLookedUpAndBecomesSelectable() async throws {
        let model = InboxScreenModel(loader: DemoInboxLoader(), repositoryLoader: DemoRepositoryPullRequestLoader())
        let closed = try #require(
            DemoRepositoryPullRequestLoader.closedPullRequests(in: InboxRepository(owner: "acme", name: "billing"))
                .first)
        let url = try #require(URL(string: "https://github.com/acme/billing/pull/\(closed.id.number)/files"))
        #expect(await model.pullRequest(openedFrom: url) == closed.id)
        #expect(model.summary(for: closed.id) != nil)
        #expect(model.linkStatus == nil)
    }

    @Test func anUnknownPullRequestIsReportedAndNotSelected() async throws {
        let model = InboxScreenModel(loader: DemoInboxLoader(), repositoryLoader: DemoRepositoryPullRequestLoader())
        let url = try #require(URL(string: "https://github.com/acme/billing/pull/99999"))
        #expect(await model.pullRequest(openedFrom: url) == nil)
        #expect(model.linkStatus == .failed("Not found on GitHub: acme/billing#99999"))
    }

    @Test func aFailedLookupIsReportedAndNotSelected() async throws {
        let model = InboxScreenModel(loader: DemoInboxLoader(), repositoryLoader: FailingLoader())
        let url = try #require(URL(string: "https://github.com/acme/billing/pull/7"))
        #expect(await model.pullRequest(openedFrom: url) == nil)
        #expect(model.linkStatus == .failed("Couldn't open the pull request: SSO required"))
    }

    @Test func aLinkToSomethingElseOpensNothing() async throws {
        let model = InboxScreenModel(loader: DemoInboxLoader(), repositoryLoader: FailingLoader())
        let url = try #require(URL(string: "https://github.com/acme/billing/issues/7"))
        #expect(await model.pullRequest(openedFrom: url) == nil)
        #expect(model.linkStatus == nil)
    }
}

private struct FailingLoader: RepositoryPullRequestLoading {
    struct Failure: LocalizedError {
        var errorDescription: String? { "SSO required" }
    }

    func openPullRequestCounts(for repositories: [InboxRepository]) async throws -> [String: Int] { [:] }

    func loadPullRequests(_ query: PullRequestQuery, after cursor: String?) async throws -> RepositoryPullRequestPage {
        throw Failure()
    }

    func pullRequest(_ id: PullRequestID) async throws -> PullRequestSummary? { throw Failure() }
}
