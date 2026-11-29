import Foundation
import Platform
import SylvraCore

/// Opens draft pull requests and issues for follow-ups with the user's GitHub account.
public struct GitHubFollowUpPublisher: FollowUpPublishing {
    private let client: GitHubClient

    public init(client: GitHubClient) {
        self.client = client
    }

    public func repositoryInfo(_ repository: RepositoryRef) async throws -> FollowUpRepositoryInfo {
        let info = try GitHubJSON.decoder.decode(
            Repository.self, from: try await client.rest(path: "repos/\(repository.fullName)"))
        return FollowUpRepositoryInfo(defaultBranch: info.defaultBranch, canPush: info.permissions?.push ?? false)
    }

    public func openDraftPullRequest(
        in repository: RepositoryRef, draft: FollowUpText.Draft, head: String, base: String
    ) async throws -> FollowUpReference {
        let answer = try await client.restWrite(
            method: "POST", path: "repos/\(repository.fullName)/pulls",
            body: NewPullRequest(title: draft.title, body: draft.body, head: head, base: base, draft: true))
        return try GitHubJSON.decoder.decode(Created.self, from: answer).reference
    }

    public func createIssue(in repository: RepositoryRef, draft: FollowUpText.Draft) async throws -> FollowUpReference {
        let answer = try await client.restWrite(
            method: "POST", path: "repos/\(repository.fullName)/issues",
            body: NewIssue(title: draft.title, body: draft.body))
        return try GitHubJSON.decoder.decode(Created.self, from: answer).reference
    }

    public func pullRequestOutcome(_ number: Int, in repository: RepositoryRef) async throws -> Bool? {
        let pull = try GitHubJSON.decoder.decode(
            PullRequest.self, from: try await client.rest(path: "repos/\(repository.fullName)/pulls/\(number)"))
        return pull.state == "open" ? nil : pull.merged ?? false
    }

    private struct Repository: Decodable, Sendable {
        struct Permissions: Decodable, Sendable { let push: Bool? }
        let defaultBranch: String
        let permissions: Permissions?
        enum CodingKeys: String, CodingKey {
            case defaultBranch = "default_branch"
            case permissions
        }
    }

    private struct NewPullRequest: Encodable, Sendable {
        let title: String
        let body: String
        let head: String
        let base: String
        let draft: Bool
    }

    private struct NewIssue: Encodable, Sendable {
        let title: String
        let body: String
    }

    private struct PullRequest: Decodable, Sendable {
        let state: String
        let merged: Bool?
    }

    private struct Created: Decodable, Sendable {
        let number: Int
        let htmlUrl: URL?
        enum CodingKeys: String, CodingKey {
            case number
            case htmlUrl = "html_url"
        }
        var reference: FollowUpReference { FollowUpReference(number: number, url: htmlUrl) }
    }
}
