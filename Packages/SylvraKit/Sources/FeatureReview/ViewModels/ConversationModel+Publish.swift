import Foundation
import SylvraCore

extension ConversationModel {
    /// Posts a comment the app wrote (the AI review's rating) on a pull request, or updates the user's earlier one
    /// that carries `marker`, so a later review doesn't add another. Returns the comment's link.
    public func publish(_ body: String, marker: String, on id: PullRequestID) async throws -> URL? {
        let loaded = try await service.loadConversation(for: id)
        let earlier = loaded.entries.last {
            $0.kind == .comment && $0.comment.viewerCanUpdate && $0.comment.body.contains(marker)
        }
        let url: URL?
        if let earlier {
            _ = try await service.updateBody(of: earlier, to: body)
            url = earlier.comment.url
        } else {
            url = try await service.addComment(pullRequestNodeID: loaded.pullRequestNodeID, body: body).comment.url
        }
        // The conversation shown is this pull request's: show the comment there too.
        if pullRequestID == id { await load(id) }
        return url
    }
}
