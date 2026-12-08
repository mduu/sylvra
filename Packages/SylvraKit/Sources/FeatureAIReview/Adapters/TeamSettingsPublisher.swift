import Foundation
import Platform

/// Opens a pull request that adds a repository's team settings (`.github/sylvra.yml`) — on the user's click,
/// with their GitHub account; the team decides in its review.
public protocol TeamSettingsPublishing: Sendable {
    /// The pull request's address. Fails with `TeamSettingsPublishError.exists` when the repository has one.
    func openPullRequest(repository: String, content: String) async throws -> URL
}

public enum TeamSettingsPublishError: Error, Equatable, LocalizedError {
    case invalidRepository(String)
    /// The repository already has team settings (their address).
    case exists(URL)

    public var errorDescription: String? {
        switch self {
        case .invalidRepository(let name): String(localized: "'\(name)' is not a repository (owner/name).")
        case .exists: String(localized: "This repository already has \(TeamSettings.path).")
        }
    }
}

/// Branch, commit and pull request through GitHub's API: nothing local is touched.
public struct GitHubTeamSettingsPublisher: TeamSettingsPublishing {
    let client: GitHubClient
    static let branch = "sylvra/team-settings"

    public init(client: GitHubClient) {
        self.client = client
    }

    public func openPullRequest(repository: String, content: String) async throws -> URL {
        let parts = repository.split(separator: "/", omittingEmptySubsequences: false).map(String.init)
        guard parts.count == 2, parts.allSatisfy(Self.isValidName) else {
            throw TeamSettingsPublishError.invalidRepository(repository)
        }
        let base = "repos/\(parts[0])/\(parts[1])"
        let info = try GitHubJSON.decoder.decode(RepositoryInfo.self, from: try await client.rest(path: base))
        if let existing = try await existingFile(base, branch: info.defaultBranch) {
            throw TeamSettingsPublishError.exists(existing)
        }
        let head = try GitHubJSON.decoder.decode(
            Reference.self, from: try await client.rest(path: "\(base)/git/ref/heads/\(info.defaultBranch)"))
        let branch = try await createBranch(base, from: head.object.sha)
        do {
            _ = try await client.restWrite(
                method: "PUT", path: "\(base)/contents/\(TeamSettings.path)",
                body: FileBody(
                    message: "Add Sylvra team settings", content: Data(content.utf8).base64EncodedString(),
                    branch: branch))
            let answer = try await client.restWrite(
                method: "POST", path: "\(base)/pulls",
                body: PullBody(
                    title: "Add Sylvra team settings", head: branch, base: info.defaultBranch, body: Self.body))
            return try GitHubJSON.decoder.decode(CreatedPullRequest.self, from: answer).htmlUrl
        } catch {
            // No branch left behind for a pull request that didn't come about.
            _ = try? await client.restWrite(
                method: "DELETE", path: "\(base)/git/refs/heads/\(branch)", body: EmptyBody())
            throw error
        }
    }

    /// GitHub's characters for owners and repositories; `.` and `..` alone would change the request's path.
    static func isValidName(_ name: String) -> Bool {
        !name.isEmpty && name != "." && name != ".."
            && name.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || "._-".contains($0)) }
    }

    static let body = """
        Adds `\(TeamSettings.path)`: how Sylvra reviews this repository, the same for everyone — the bar a change \
        must meet before its rating is posted, the fix loop, hints, paths to skip or to look at closely, the \
        rating comment and the review's language.

        Reference: \(TeamSettings.documentation?.absoluteString ?? "docs/team-settings.md")
        """

    /// The file's address on the default branch, or `nil` when there is none.
    private func existingFile(_ base: String, branch: String) async throws -> URL? {
        let data: Data
        do {
            data = try await client.rest(
                path: "\(base)/contents/\(TeamSettings.path)", query: [URLQueryItem(name: "ref", value: branch)])
        } catch GitHubError.http(status: 404, _) {
            return nil
        }
        // It exists: without an address in the answer, the repository's page for it.
        return (try? GitHubJSON.decoder.decode(ExistingFile.self, from: data))?.htmlUrl
            ?? URL(string: "https://github.com/\(base.dropFirst("repos/".count))/blob/\(branch)/\(TeamSettings.path)")
            ?? URL(fileURLWithPath: "/")
    }

    /// `sylvra/team-settings`, or with a number when an earlier attempt left that branch.
    private func createBranch(_ base: String, from sha: String) async throws -> String {
        for attempt in 1...5 {
            let name = attempt == 1 ? Self.branch : "\(Self.branch)-\(attempt)"
            do {
                _ = try await client.restWrite(
                    method: "POST", path: "\(base)/git/refs", body: NewReference(ref: "refs/heads/\(name)", sha: sha))
                return name
            } catch GitHubError.http(status: 422, _) {
                continue
            }
        }
        throw GitHubError.http(status: 422, message: "Couldn't create a branch for the pull request")
    }

    private struct RepositoryInfo: Decodable {
        let defaultBranch: String
        enum CodingKeys: String, CodingKey { case defaultBranch = "default_branch" }
    }

    private struct Reference: Decodable {
        struct Object: Decodable { let sha: String }
        let object: Object
    }

    private struct ExistingFile: Decodable {
        let htmlUrl: URL?
        enum CodingKeys: String, CodingKey { case htmlUrl = "html_url" }
    }

    private struct EmptyBody: Encodable, Sendable {}

    private struct NewReference: Encodable, Sendable {
        let ref: String
        let sha: String
    }

    private struct FileBody: Encodable, Sendable {
        let message: String
        let content: String
        let branch: String
    }

    private struct PullBody: Encodable, Sendable {
        let title: String
        let head: String
        let base: String
        let body: String
    }

    private struct CreatedPullRequest: Decodable {
        let htmlUrl: URL
        enum CodingKeys: String, CodingKey { case htmlUrl = "html_url" }
    }
}

/// Pretends to open the pull request (demo mode, previews).
public struct DemoTeamSettingsPublisher: TeamSettingsPublishing {
    public init() {}

    public func openPullRequest(repository: String, content: String) async throws -> URL {
        try await Task.sleep(for: .milliseconds(600))
        return URL(string: "https://github.com/\(repository)/pull/1") ?? URL(fileURLWithPath: "/")
    }
}
