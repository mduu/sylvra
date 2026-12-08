import Foundation
import Platform
import SylvraCore

/// Reads a repository's team settings from GitHub, from the branch a pull request goes into: what the team
/// agreed on, not what the pull request under review says about itself (a pull request could otherwise ignore
/// its own files or lower its bar). A change to the file in the pull request is reviewed like any other.
public struct GitHubTeamSettingsLoader: Sendable {
    let client: GitHubClient

    public init(client: GitHubClient) {
        self.client = client
    }

    /// The settings on `ref` (`nil`: the default branch), or `nil` when the repository has none or they can't be
    /// read.
    public func settings(for id: PullRequestID, ref: String?) async -> TeamSettings? {
        let query = ref.map { [URLQueryItem(name: "ref", value: $0)] } ?? []
        do {
            let data = try await client.rest(
                path: "repos/\(id.owner)/\(id.repository)/contents/\(TeamSettings.path)", query: query,
                accept: "application/vnd.github.raw+json")
            return TeamSettings.parse(String(decoding: data, as: UTF8.self))
        } catch {
            return nil
        }
    }
}
