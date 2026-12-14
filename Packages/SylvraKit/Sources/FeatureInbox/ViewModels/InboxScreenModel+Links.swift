import Foundation
import SylvraCore

/// Pull request links from elsewhere (a chat, an e-mail) put on the to-do list in one go: pasted or dropped on the
/// inbox; or a link opened with Sylvra.
extension InboxScreenModel {
    public enum LinkStatus: Equatable, Sendable {
        case adding(count: Int)
        case failed(String)
    }

    /// The text holds links to pull requests (what a paste or drop can add).
    public static func holdsPullRequestLinks(_ text: String) -> Bool {
        !PullRequestReference.links(in: text).isEmpty
    }

    /// Looks up the pull requests linked in `text` (whatever their state or repository) and puts them on the
    /// to-do list. Returns the first one as GitHub names it, to select it; `nil` when the text links none (also
    /// reported) or none was found.
    @discardableResult
    public func addTodos(linkedIn text: String) async -> PullRequestID? {
        let ids = PullRequestReference.links(in: text)
        guard let repositoryLoader else { return nil }
        guard !ids.isEmpty else {
            linkStatus = .failed(String(localized: "No links to pull requests on the clipboard"))
            return nil
        }
        linkStatus = .adding(count: ids.count)
        var added: [PullRequestID] = []
        var missing: [PullRequestID] = []
        var failure: String?
        for id in ids {
            do {
                let summary: PullRequestSummary?
                if let known = latestSummary(for: id) {
                    summary = known
                } else {
                    summary = try await repositoryLoader.pullRequest(id)
                }
                guard let summary else {
                    missing.append(id)
                    continue
                }
                addTodo(summary)
                added.append(summary.id)
            } catch {
                failure = (error as? LocalizedError)?.errorDescription ?? String(describing: error)
            }
        }
        if let failure {
            linkStatus = .failed(String(localized: "Couldn't add the pull request: \(failure)"))
        } else if !missing.isEmpty {
            let names = missing.map(\.description).joined(separator: ", ")
            linkStatus = .failed(String(localized: "Not found on GitHub: \(names)"))
        } else {
            linkStatus = nil
        }
        return added.first
    }

    /// A pull request link opened with Sylvra from outside (`open -a Sylvra <link>`, another app): returns the pull
    /// request to select, as GitHub names it, after making it selectable; `nil` when the link names none, or when
    /// it can't be found (reported in `linkStatus`).
    public func pullRequest(openedFrom url: URL) async -> PullRequestID? {
        guard let id = PullRequestReference.links(in: url.absoluteString).first else { return nil }
        if summary(for: id) != nil { return id }
        guard let repositoryLoader else { return id }
        linkStatus = .adding(count: 1)
        do {
            guard let summary = try await repositoryLoader.pullRequest(id) else {
                linkStatus = .failed(String(localized: "Not found on GitHub: \(id.description)"))
                return nil
            }
            remember(summary)
            linkStatus = nil
            return summary.id
        } catch {
            let failure = (error as? LocalizedError)?.errorDescription ?? String(describing: error)
            linkStatus = .failed(String(localized: "Couldn't open the pull request: \(failure)"))
            return nil
        }
    }

    public func dismissLinkStatus() {
        linkStatus = nil
    }

    func matchesSearch(_ pullRequest: PullRequestSummary) -> Bool {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return true }
        // Links (also a whole chat message holding them) find the pull requests they name.
        let linked = linkedInSearch(query)
        if !linked.isEmpty { return linked.contains(pullRequest.id.description.lowercased()) }
        return [pullRequest.title, pullRequest.id.description, pullRequest.author.login, pullRequest.headRefName]
            .contains { $0.localizedCaseInsensitiveContains(query) }
    }

    /// The pull requests the search text links to (owner and repository in lowercase, as GitHub ignores their
    /// case), detected once per text rather than per pull request.
    private func linkedInSearch(_ query: String) -> Set<String> {
        if let cached = linkedSearchCache, cached.query == query { return cached.ids }
        let ids = Set(PullRequestReference.links(in: query).map { $0.description.lowercased() })
        linkedSearchCache = (query, ids)
        return ids
    }
}
