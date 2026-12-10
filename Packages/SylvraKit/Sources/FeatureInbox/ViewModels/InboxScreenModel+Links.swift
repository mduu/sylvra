import Foundation
import SylvraCore

/// Pull request links from elsewhere (a chat, an e-mail) put on the to-do list in one go: pasted or dropped on the
/// inbox.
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
    /// to-do list. Returns the first one, to select it; `nil` when the text links none or none was found.
    @discardableResult
    public func addTodos(linkedIn text: String) async -> PullRequestID? {
        let ids = PullRequestReference.links(in: text)
        guard !ids.isEmpty, let repositoryLoader else { return nil }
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
                added.append(id)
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

    public func dismissLinkStatus() {
        linkStatus = nil
    }
}
