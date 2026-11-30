import Foundation
import SylvraCore

/// Loads the pull requests shown in the inbox.
public protocol InboxLoading: Sendable {
    func loadInbox(scope: InboxScope) async throws -> InboxSnapshot
}

/// Finds repositories to add to the inbox.
public protocol RepositorySearching: Sendable {
    /// Repositories matching a GitHub search text (e.g. `org:acme billing`).
    func searchRepositories(matching text: String) async throws -> [InboxRepository]
}

/// Pull requests of chosen repositories, independent of the user's involvement.
public protocol RepositoryPullRequestLoading: Sendable {
    /// Number of open pull requests per repository (keyed by `InboxRepository.id`).
    func openPullRequestCounts(for repositories: [InboxRepository]) async throws -> [String: Int]

    /// One page of a search, most recently updated first.
    /// - Parameter cursor: `nextCursor` of the previous page; `nil` for the first page.
    func loadPullRequests(_ query: PullRequestQuery, after cursor: String?) async throws -> RepositoryPullRequestPage

    /// One pull request, whatever its state; `nil` when the repository has none with that number (or it is an
    /// issue).
    func pullRequest(_ id: PullRequestID) async throws -> PullRequestSummary?
}

/// A page of pull requests found on GitHub.
public struct RepositoryPullRequestPage: Sendable, Equatable {
    public var pullRequests: [PullRequestSummary]
    public var totalCount: Int
    /// Cursor for the next page; `nil` when everything is loaded.
    public var nextCursor: String?

    public init(pullRequests: [PullRequestSummary], totalCount: Int, nextCursor: String?) {
        self.pullRequests = pullRequests
        self.totalCount = totalCount
        self.nextCursor = nextCursor
    }
}
