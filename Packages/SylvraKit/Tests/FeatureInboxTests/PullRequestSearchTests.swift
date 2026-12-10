import Foundation
import SylvraCore
import Testing

@testable import FeatureInbox

@MainActor
struct PullRequestSearchTests {
    private let billing = InboxRepository(owner: "acme", name: "billing")

    @Test func searchesClosedPullRequestsAndFallsBackToOwners() {
        #expect(
            PullRequestQuery(repositories: [billing], state: .closed).searchQuery
                == "is:pr is:closed archived:false sort:updated-desc repo:acme/billing")
        #expect(
            PullRequestQuery(repositories: [], text: "vat", state: .all).searchQuery
                == "is:pr archived:false sort:updated-desc involves:@me vat")
        // Too many repositories for GitHub's limit: their owners, a superset, instead of dropping some.
        let repositories = (1...20).map { InboxRepository(owner: $0 % 2 == 0 ? "acme" : "globex", name: "repo-\($0)") }
        let query = PullRequestQuery(repositories: repositories, state: .closed).searchQuery
        #expect(query == "is:pr is:closed archived:false sort:updated-desc user:acme user:globex")
    }

    @Test func parsesPullRequestReferences() {
        let id = PullRequestID(owner: "acme", repository: "billing", number: 812)
        #expect(PullRequestReference("812") == .number(812))
        #expect(PullRequestReference(" #812 ") == .number(812))
        #expect(PullRequestReference("acme/billing#812") == .pullRequest(id))
        #expect(PullRequestReference("https://github.com/acme/billing/pull/812") == .pullRequest(id))
        #expect(PullRequestReference("https://github.com/acme/billing/pull/812/files") == .pullRequest(id))
        #expect(PullRequestReference("https://github.example.com/acme/billing/pull/812") == .pullRequest(id))
        #expect(PullRequestReference("https://github.com/acme/billing/issues/812") == nil)
        #expect(PullRequestReference("fix 812") == nil)
        #expect(PullRequestReference("#0") == nil)
        #expect(PullRequestReference("") == nil)
        let payments = InboxRepository(owner: "acme", name: "payments")
        #expect(
            PullRequestQuery(repositories: [billing, payments], text: "#812").namedPullRequests
                == [id, PullRequestID(owner: "acme", repository: "payments", number: 812)])
        #expect(PullRequestQuery(repositories: [], text: "#812").namedPullRequests.isEmpty)
    }

    @Test func browsesClosedAndMergedPullRequests() async {
        let browser = PullRequestSearchModel(
            repositories: [billing], loader: DemoRepositoryPullRequestLoader(pageSize: 100))
        await browser.load(matching: "", state: .closed, excludingAuthors: [])
        #expect(!browser.pullRequests.isEmpty)
        #expect(browser.pullRequests.allSatisfy { $0.state == .merged || $0.state == .closed })
        #expect(browser.pullRequests.contains { $0.id.number == 812 })
        await browser.load(matching: "", state: .all, excludingAuthors: [])
        #expect(Set(browser.pullRequests.compactMap(\.state)) == [.open, .merged, .closed])
    }

    @Test func looksUpANumberWhateverItsState() async {
        let browser = PullRequestSearchModel(repositories: [billing], loader: DemoRepositoryPullRequestLoader())
        // An open search finds the merged pull request by its number.
        await browser.load(matching: "#812", state: .open, excludingAuthors: [])
        #expect(browser.pullRequests.map(\.id.number) == [812])
        #expect(!browser.canLoadMore)
        await browser.load(matching: "99999", excludingAuthors: [])
        #expect(browser.loadState == .loaded)
        #expect(browser.pullRequests.isEmpty)
    }

    @Test func closedStateReplacesTheInboxSectionsWithASearch() async {
        let model = InboxScreenModel(loader: DemoInboxLoader(), repositoryLoader: DemoRepositoryPullRequestLoader())
        await model.refresh()
        await model.addRepository(billing)
        #expect(model.gitHubSearchMode == nil)
        model.setState(.closed)
        #expect(model.gitHubSearchMode == .replacesSections)
        #expect(model.filter.hasTemporaryFilters)
        await model.searchOnGitHub()
        let results = model.gitHubSearchResults
        #expect(!results.isEmpty)
        #expect(results.allSatisfy { $0.id.repository == "billing" && $0.state != .open })
        // Found pull requests can be selected.
        #expect(model.summary(for: results[0].id) != nil)
        model.clearTemporaryFilters()
        #expect(model.filter.state == .open)
        #expect(model.gitHubSearchMode == nil)
    }

    @Test func aNumberInTheInboxSearchLooksItUpOnGitHub() async {
        let model = InboxScreenModel(loader: DemoInboxLoader(), repositoryLoader: DemoRepositoryPullRequestLoader())
        await model.refresh()
        await model.addRepository(billing)
        let old = DemoRepositoryPullRequestLoader.closedPullRequests(in: billing).last
        let number = try? #require(old?.id.number)
        model.searchText = "#\(number ?? 0)"
        #expect(model.gitHubSearchMode == .namedPullRequests)
        #expect(model.gitHubSearchKey?.state == .all)
        await model.searchOnGitHub(debounce: .zero)
        #expect(model.gitHubSearchResults.map(\.id) == [old?.id].compactMap { $0 })
        // A number the inbox lists already isn't listed twice.
        model.searchText = "1234"
        await model.searchOnGitHub(debounce: .zero)
        #expect(model.visibleSections.flatMap(\.pullRequests).contains { $0.id.number == 1234 })
        #expect(model.gitHubSearchResults.isEmpty)
    }

    @Test func closedStateGroupsTheBrowsedRepositoryInOneList() async {
        let model = InboxScreenModel(loader: DemoInboxLoader(), repositoryLoader: DemoRepositoryPullRequestLoader())
        await model.refresh()
        model.openRepository(billing)
        model.setState(.closed)
        #expect(model.gitHubSearchMode == nil)
        await model.browser?.load(matching: "", state: .closed, excludingAuthors: [])
        #expect(model.browserGroups.map(\.title) == ["Closed & merged"])
    }
}

/// Links from a chat: whole messages, Safe Links, several at once.
struct PullRequestLinkTests {
    private let id = PullRequestID(owner: "acme", repository: "billing", number: 812)

    @Test func findsLinksInAMessage() {
        let message = """
            Kannst du das reviewen? https://github.com/acme/billing/pull/812/files#diff-1 und
            <https://github.com/acme/web/pull/7>. Danke! https://github.com/acme/billing/pull/812
            """
        #expect(
            PullRequestReference.links(in: message)
                == [id, PullRequestID(owner: "acme", repository: "web", number: 7)])
        #expect(PullRequestReference.names(message))
        #expect(!PullRequestReference.names("export rounding"))
        #expect(PullRequestReference.links(in: "https://github.com/acme/billing/issues/812").isEmpty)
    }

    @Test func unwrapsSafeLinks() {
        let wrapped =
            "https://eur02.safelinks.protection.outlook.com/?url=https%3A%2F%2Fgithub.com%2Facme%2Fbilling%2Fpull%2F812"
            + "&data=05%7C02&reserved=0"
        #expect(PullRequestReference.links(in: wrapped) == [id])
        #expect(PullRequestReference(wrapped) == .pullRequest(id))
    }

    @Test func aLinkWithNewlinesStillNamesItsPullRequest() {
        #expect(PullRequestReference("https://github.com/acme/billing/pull/812\n") == .pullRequest(id))
        #expect(
            PullRequestQuery(repositories: [], text: "see https://github.com/acme/billing/pull/812").namedPullRequests
                == [id])
    }
}
