import Foundation
import Platform
import SylvraCore

/// Pull requests of repositories via GitHub search (paged, newest activity first), and single ones by number.
public struct GitHubRepositoryPullRequestLoader: RepositoryPullRequestLoading {
    private let client: GitHubClient
    private let pageSize: Int

    public init(client: GitHubClient, pageSize: Int = 40) {
        self.client = client
        self.pageSize = pageSize
    }

    public func openPullRequestCounts(for repositories: [InboxRepository]) async throws -> [String: Int] {
        guard !repositories.isEmpty else { return [:] }
        let response = try await client.graphQL(
            Self.countQuery(count: repositories.count),
            variables: GitHubInboxLoader.variables(repositories.map { "is:pr is:open repo:\($0.fullName)" }),
            as: [String: CountResult].self)
        var counts: [String: Int] = [:]
        for (index, repository) in repositories.enumerated() {
            counts[repository.id] = response["s\(index)"]?.issueCount
        }
        return counts
    }

    public func loadPullRequests(_ query: PullRequestQuery, after cursor: String?) async throws
        -> RepositoryPullRequestPage
    {
        let response = try await client.graphQL(
            Self.pageQuery(pageSize: pageSize),
            variables: ["q": .string(query.searchQuery), "after": cursor.map(GraphQLValue.string) ?? .null],
            as: PageResponse.self)
        let search = response.search
        return RepositoryPullRequestPage(
            pullRequests: search.nodes.compactMap { $0?.summary },
            totalCount: search.issueCount,
            nextCursor: search.pageInfo.hasNextPage ? search.pageInfo.endCursor : nil)
    }

    public func pullRequest(_ id: PullRequestID) async throws -> PullRequestSummary? {
        do {
            let response = try await client.graphQL(
                Self.pullRequestQuery,
                variables: [
                    "owner": .string(id.owner), "name": .string(id.repository), "number": .int(id.number),
                ],
                as: PullRequestResponse.self)
            return response.repository?.issueOrPullRequest?.summary
        } catch GitHubError.graphQL(let messages) where messages.allSatisfy(Self.isNotFound) {
            // No such number, or no such repository (or none the token can see).
            return nil
        }
    }

    private static func isNotFound(_ message: String) -> Bool {
        message.localizedCaseInsensitiveContains("Could not resolve")
    }

    /// `issueOrPullRequest`, not `pullRequest`: a number that is an issue isn't an error, just no pull request.
    static let pullRequestQuery = """
        query($owner: String!, $name: String!, $number: Int!) {
          repository(owner: $owner, name: $name) {
            issueOrPullRequest(number: $number) { ...PR }
          }
        }

        """ + PullRequestNode.fragment

    static func countQuery(count: Int) -> String {
        let indices = 0..<count
        let parameters = indices.map { "$q\($0): String!" }.joined(separator: ", ")
        let searches = indices.map { "s\($0): search(query: $q\($0), type: ISSUE, first: 0) { issueCount }" }
        return "query(\(parameters)) {\n\(searches.joined(separator: "\n"))\n}"
    }

    static func pageQuery(pageSize: Int) -> String {
        """
        query($q: String!, $after: String) {
          search(query: $q, type: ISSUE, first: \(pageSize), after: $after) {
            issueCount
            pageInfo { hasNextPage endCursor }
            nodes { ...PR }
          }
        }

        """ + PullRequestNode.fragment
    }

    private struct PullRequestResponse: Decodable, Sendable {
        let repository: Repository?
        struct Repository: Decodable, Sendable { let issueOrPullRequest: PullRequestNode? }
    }

    private struct CountResult: Decodable, Sendable {
        let issueCount: Int
    }

    private struct PageResponse: Decodable, Sendable {
        let search: Search
        struct Search: Decodable, Sendable {
            let issueCount: Int
            let pageInfo: PageInfo
            let nodes: [PullRequestNode?]
        }
        struct PageInfo: Decodable, Sendable {
            let hasNextPage: Bool
            let endCursor: String?
        }
    }
}
