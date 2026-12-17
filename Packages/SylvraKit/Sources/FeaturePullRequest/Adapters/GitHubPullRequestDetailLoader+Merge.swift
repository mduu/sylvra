import Foundation
import Platform
import SylvraCore

extension DetailNode {
    struct AutoMergeNode: Decodable, Sendable { let mergeMethod: String? }

    /// The repository with what merging needs: the allowed methods and the commit message settings.
    struct RepositoryNode: Decodable, Sendable {
        let name: String
        let owner: LoginNode
        let viewerPermission: String?
        let viewerDefaultMergeMethod: String?
        let mergeCommitAllowed: Bool?
        let squashMergeAllowed: Bool?
        let rebaseMergeAllowed: Bool?
        let mergeCommitTitle: String?
        let mergeCommitMessage: String?
        let squashMergeCommitTitle: String?
        let squashMergeCommitMessage: String?
    }

    /// The merge methods the repository allows and what the viewer may do (`nil` without the node ID).
    var mergeOptions: MergeOptions? {
        guard let id else { return nil }
        var methods: [MergeMethod] = []
        if repository.mergeCommitAllowed == true { methods.append(.merge) }
        if repository.squashMergeAllowed == true { methods.append(.squash) }
        if repository.rebaseMergeAllowed == true { methods.append(.rebase) }
        // GitHub's default for the viewer (their last choice in the repository) leads.
        if let preferred = repository.viewerDefaultMergeMethod.flatMap(MergeMethod.init(rawValue:)),
            let index = methods.firstIndex(of: preferred)
        {
            methods.insert(methods.remove(at: index), at: 0)
        }
        var options = MergeOptions(
            pullRequestNodeID: id, methods: methods,
            viewerCanMerge: ["WRITE", "MAINTAIN", "ADMIN"].contains(repository.viewerPermission ?? ""),
            viewerCanEnableAutoMerge: viewerCanEnableAutoMerge ?? false,
            viewerCanBypassRules: viewerCanMergeAsAdmin ?? false,
            autoMerge: autoMergeRequest?.mergeMethod.flatMap(MergeMethod.init(rawValue:)))
        options.viewerCanMarkReady = viewerCanUpdate ?? false
        options.messageSettings = MergeMessageSettings(
            mergeTitle: repository.mergeCommitTitle, mergeMessage: repository.mergeCommitMessage,
            squashTitle: repository.squashMergeCommitTitle, squashMessage: repository.squashMergeCommitMessage)
        return options
    }
}

extension GitHubPullRequestDetailLoader: PullRequestMerging {
    /// `expectedHeadOid`: GitHub refuses when commits were pushed after the reviewer last saw the pull request.
    public func merge(
        _ options: MergeOptions, method: MergeMethod, message: MergeMessageChoice, expectedHeadSHA: String
    ) async throws {
        _ = try await client.graphQL(
            """
            mutation($id: ID!, $method: PullRequestMergeMethod!, $head: GitObjectID!, $headline: String, $body: String) {
              mergePullRequest(input: {
                pullRequestId: $id, mergeMethod: $method, expectedHeadOid: $head,
                commitHeadline: $headline, commitBody: $body
              }) { clientMutationId }
            }
            """,
            variables: [
                "id": .string(options.pullRequestNodeID), "method": .string(method.rawValue),
                "head": .string(expectedHeadSHA),
            ].merging(message.variables) { $1 },
            as: MutationAnswer.self)
    }

    public func enableAutoMerge(
        _ options: MergeOptions, method: MergeMethod, message: MergeMessageChoice
    ) async throws {
        _ = try await client.graphQL(
            """
            mutation($id: ID!, $method: PullRequestMergeMethod!, $headline: String, $body: String) {
              enablePullRequestAutoMerge(input: {
                pullRequestId: $id, mergeMethod: $method, commitHeadline: $headline, commitBody: $body
              }) { clientMutationId }
            }
            """,
            variables: ["id": .string(options.pullRequestNodeID), "method": .string(method.rawValue)]
                .merging(message.variables) { $1 },
            as: MutationAnswer.self)
    }

    public func markReadyForReview(_ options: MergeOptions) async throws {
        _ = try await client.graphQL(
            """
            mutation($id: ID!) {
              markPullRequestReadyForReview(input: {pullRequestId: $id}) { clientMutationId }
            }
            """,
            variables: ["id": .string(options.pullRequestNodeID)], as: MutationAnswer.self)
    }

    public func disableAutoMerge(_ options: MergeOptions) async throws {
        _ = try await client.graphQL(
            """
            mutation($id: ID!) {
              disablePullRequestAutoMerge(input: {pullRequestId: $id}) { clientMutationId }
            }
            """,
            variables: ["id": .string(options.pullRequestNodeID)], as: MutationAnswer.self)
    }
}

extension MergeMessageChoice {
    /// What GitHub gets: `null` for a part it writes itself.
    fileprivate var variables: [String: GraphQLValue] {
        ["headline": headline.map(GraphQLValue.string) ?? .null, "body": body.map(GraphQLValue.string) ?? .null]
    }
}

/// The mutations' answers carry nothing Sylvra needs: the pull request is reloaded afterwards.
private struct MutationAnswer: Decodable, Sendable {}
