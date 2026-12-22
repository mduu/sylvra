import Foundation
import Observation
import Platform
import SylvraCore

/// Pull requests found on GitHub, loaded page by page: all of one repository (the repository browser), or closed
/// and merged ones of the inbox repositories. A text naming pull requests (`#1234`, a link) looks them up directly.
@MainActor
@Observable
public final class PullRequestSearchModel {
    public enum LoadState: Equatable {
        case loading
        case loaded
        case failed(String)
    }

    /// Where it searches; empty: the pull requests the user is involved in, in all repositories.
    public let repositories: [InboxRepository]
    public private(set) var pullRequests: [PullRequestSummary] = []
    public private(set) var totalCount = 0
    public private(set) var loadState: LoadState = .loading
    public private(set) var isLoadingMore = false
    /// The search of the list (the last one asked for, while it loads).
    public private(set) var query: PullRequestQuery

    private var nextCursor: String?
    private let loader: any RepositoryPullRequestLoading
    private static let logger = SylvraLog.logger("inbox")

    public init(repositories: [InboxRepository], loader: any RepositoryPullRequestLoading) {
        self.repositories = repositories
        self.loader = loader
        query = PullRequestQuery(repositories: repositories)
    }

    /// Counts finished loads and pages, also those that changed nothing.
    public private(set) var completedLoads = 0

    public var canLoadMore: Bool { nextCursor != nil }
    /// Search text of the list (the sidebar search, sent to GitHub).
    public var searchText: String { query.text }

    /// Loads the first page of a search (empty text: all pull requests in the state).
    public func load(
        matching text: String, state: PullRequestStateFilter = .open, excludingAuthors excludedAuthors: [String]
    ) async {
        let query = PullRequestQuery(
            repositories: repositories, text: text, state: state, excludedAuthors: excludedAuthors)
        if query != self.query { loadState = .loading }
        self.query = query
        do {
            let page = try await load(query)
            guard query == self.query else { return }
            pullRequests = page.pullRequests
            totalCount = page.totalCount
            nextCursor = page.nextCursor
            loadState = .loaded
            completedLoads += 1
        } catch is CancellationError {
        } catch {
            Self.logger.error("Searching pull requests failed: \(String(describing: error), privacy: .public)")
            guard query == self.query else { return }
            loadState = .failed((error as? LocalizedError)?.errorDescription ?? String(describing: error))
        }
    }

    /// Loads the same search again (the refresh button).
    public func reload() async {
        await load(matching: query.text, state: query.state, excludingAuthors: query.excludedAuthors)
    }

    public func loadMore() async {
        guard let cursor = nextCursor, !isLoadingMore else { return }
        isLoadingMore = true
        defer { isLoadingMore = false }
        let query = query
        do {
            let page = try await loader.loadPullRequests(query, after: cursor)
            guard query == self.query else { return }
            let known = Set(pullRequests.map(\.id))
            pullRequests += page.pullRequests.filter { !known.contains($0.id) }
            completedLoads += 1
            nextCursor = page.nextCursor
        } catch {
            Self.logger.error("Loading more pull requests failed: \(String(describing: error), privacy: .public)")
        }
    }

    /// Named pull requests are looked up, whatever their state; anything else is searched.
    private func load(_ query: PullRequestQuery) async throws -> RepositoryPullRequestPage {
        let named = query.namedPullRequests
        guard !named.isEmpty else { return try await loader.loadPullRequests(query, after: nil) }
        let loader = loader
        let found = try await withThrowingTaskGroup(of: PullRequestSummary?.self) { group in
            for id in named { group.addTask { try await loader.pullRequest(id) } }
            var found: [PullRequestSummary] = []
            for try await pullRequest in group { pullRequest.map { found.append($0) } }
            return found
        }
        let sorted = found.sorted { $0.updatedAt > $1.updatedAt }
        return RepositoryPullRequestPage(pullRequests: sorted, totalCount: sorted.count, nextCursor: nil)
    }
}
