import Foundation
import Platform
import SylvraCore
import Testing

@testable import FeatureAIReview

/// Creating a repository's team settings as a pull request, and reading them from the branch a pull request
/// goes into — against a scripted GitHub, never the real one.
struct TeamSettingsPublisherTests {
    private func client(_ transport: GitHubScript) -> GitHubClient {
        GitHubClient(tokenProvider: TestToken(), transport: transport, retryDelays: [])
    }

    @Test func opensThePullRequestOnANewBranch() async throws {
        let transport = GitHubScript()
        let url = try await GitHubTeamSettingsPublisher(client: client(transport))
            .openPullRequest(repository: "acme/billing", content: "bar: strict\n")
        #expect(url.absoluteString == "https://github.com/acme/billing/pull/5")
        let calls = transport.calls
        #expect(calls.contains("POST /repos/acme/billing/git/refs"))
        #expect(calls.contains("PUT /repos/acme/billing/contents/.github/sylvra.yml"))
        #expect(calls.last == "POST /repos/acme/billing/pulls")
    }

    @Test func takesTheNextBranchNameWhenOneIsLeftAndRemovesItsBranchWhenItFails() async throws {
        let transport = GitHubScript()
        transport.takenBranches = ["sylvra/team-settings"]
        transport.failsPullRequest = true
        await #expect(throws: GitHubError.self) {
            try await GitHubTeamSettingsPublisher(client: client(transport))
                .openPullRequest(repository: "acme/billing", content: "bar: strict\n")
        }
        #expect(transport.calls.last == "DELETE /repos/acme/billing/git/refs/heads/sylvra/team-settings-2")
    }

    @Test func neverOverwritesTheTeamsFileNorTakesAPathAsRepository() async throws {
        let transport = GitHubScript()
        transport.hasFile = true
        await #expect(throws: TeamSettingsPublishError.self) {
            try await GitHubTeamSettingsPublisher(client: client(transport))
                .openPullRequest(repository: "acme/billing", content: "bar: strict\n")
        }
        #expect(!transport.calls.contains { $0.hasPrefix("POST") || $0.hasPrefix("PUT") })
        for name in ["acme/..", "acme/billing?x=1", "acme", "acme/bil ling", "/billing"] {
            await #expect(throws: TeamSettingsPublishError.invalidRepository(name)) {
                try await GitHubTeamSettingsPublisher(client: client(transport))
                    .openPullRequest(repository: name, content: "")
            }
        }
    }

    @Test func readsTheSettingsOfTheBaseBranch() async throws {
        let transport = GitHubScript()
        transport.hasFile = true
        let id = PullRequestID(owner: "acme", repository: "billing", number: 7)
        let settings = await GitHubTeamSettingsLoader(client: client(transport)).settings(for: id, ref: "develop")
        #expect(settings?.bar == .veryStrict)
        #expect(transport.queries.last == "ref=develop")
        transport.hasFile = false
        #expect(await GitHubTeamSettingsLoader(client: client(transport)).settings(for: id, ref: nil) == nil)
    }
}

/// Answers like GitHub for one repository and records what was asked.
private final class GitHubScript: HTTPTransport, @unchecked Sendable {
    var calls: [String] = []
    var queries: [String] = []
    var hasFile = false
    var takenBranches: Set<String> = []
    var failsPullRequest = false

    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let method = request.httpMethod ?? "GET"
        let path = request.url?.path ?? ""
        calls.append("\(method) \(path)")
        queries.append(request.url?.query ?? "")
        var (status, body) = (200, "{}")
        switch (method, path) {
        case ("GET", "/repos/acme/billing"): body = #"{"default_branch": "main"}"#
        case ("GET", "/repos/acme/billing/contents/.github/sylvra.yml"):
            if hasFile {
                body =
                    request.value(forHTTPHeaderField: "Accept")?.contains("raw") == true
                    ? "bar: very-strict\n"
                    : #"{"html_url": "https://github.com/acme/billing/blob/main/.github/sylvra.yml"}"#
            } else {
                (status, body) = (404, #"{"message": "Not Found"}"#)
            }
        case ("GET", "/repos/acme/billing/git/ref/heads/main"): body = #"{"object": {"sha": "abc"}}"#
        case ("POST", "/repos/acme/billing/git/refs"):
            let ref = (try? JSONSerialization.jsonObject(with: request.httpBody ?? Data()) as? [String: String])?["ref"]
            let name = ref?.replacingOccurrences(of: "refs/heads/", with: "") ?? ""
            status = takenBranches.contains(name) ? 422 : 201
            takenBranches.insert(name)
        case ("POST", "/repos/acme/billing/pulls"):
            (status, body) =
                failsPullRequest
                ? (403, #"{"message": "Forbidden"}"#)
                : (201, #"{"html_url": "https://github.com/acme/billing/pull/5"}"#)
        default: status = method == "PUT" ? 201 : 200
        }
        let response = HTTPURLResponse(
            url: request.url ?? URL(fileURLWithPath: "/"), statusCode: status, httpVersion: nil, headerFields: nil)
        return (Data(body.utf8), response ?? HTTPURLResponse())
    }
}

private struct TestToken: GitHubTokenProviding {
    func token() async throws -> String? { "secret" }
}
