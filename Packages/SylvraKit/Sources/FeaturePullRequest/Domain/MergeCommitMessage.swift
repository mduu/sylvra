import Foundation

/// The commit message GitHub writes for a merge commit or a squash merge.
public struct MergeCommitMessage: Sendable, Equatable {
    public var headline: String
    public var body: String

    public init(headline: String, body: String) {
        self.headline = headline
        self.body = body
    }
}

/// The repository's settings for the default commit message (GitHub: *Settings ▸ Pull Requests*); `nil`: GitHub's
/// own default.
public struct MergeMessageSettings: Sendable, Equatable {
    /// `MERGE_MESSAGE` or `PR_TITLE`.
    public var mergeTitle: String?
    /// `PR_TITLE`, `PR_BODY` or `BLANK`.
    public var mergeMessage: String?
    /// `PR_TITLE` or `COMMIT_OR_PR_TITLE`.
    public var squashTitle: String?
    /// `PR_BODY`, `COMMIT_MESSAGES` or `BLANK`.
    public var squashMessage: String?

    public init(
        mergeTitle: String? = nil, mergeMessage: String? = nil, squashTitle: String? = nil,
        squashMessage: String? = nil
    ) {
        self.mergeTitle = mergeTitle
        self.mergeMessage = mergeMessage
        self.squashTitle = squashTitle
        self.squashMessage = squashMessage
    }
}

extension PullRequestDetail {
    /// The commit message GitHub would write for `method` (`nil`: a rebase writes none). Shown to be changed;
    /// what the user leaves unchanged is left to GitHub, which also adds co-author lines.
    public func defaultMergeMessage(for method: MergeMethod) -> MergeCommitMessage? {
        let settings = mergeOptions?.messageSettings ?? MergeMessageSettings()
        let number = summary.id.number
        let titleWithNumber = "\(summary.title) (#\(number))"
        switch method {
        case .rebase:
            return nil
        case .merge:
            let headline =
                settings.mergeTitle == "PR_TITLE"
                ? titleWithNumber
                : "Merge pull request #\(number) from \(headOwner ?? summary.id.owner)/\(summary.headRefName)"
            let body: String =
                switch settings.mergeMessage {
                case "PR_BODY": self.body
                case "BLANK": ""
                default: summary.title
                }
            return MergeCommitMessage(headline: headline, body: body)
        case .squash:
            let headline =
                settings.squashTitle != "PR_TITLE" && commits.count == 1
                ? "\(commits[0].subject) (#\(number))" : titleWithNumber
            let body: String =
                switch settings.squashMessage {
                case "PR_BODY": self.body
                case "BLANK": ""
                default:
                    commits.count == 1
                        ? commits[0].body
                        : commits.map { $0.body.isEmpty ? "* \($0.subject)" : "* \($0.subject)\n\n\($0.body)" }
                            .joined(separator: "\n\n")
                }
            return MergeCommitMessage(headline: headline, body: body)
        }
    }
}

/// What is sent as the commit message: only what the user changed (`nil`: GitHub writes that part itself).
public struct MergeMessageChoice: Sendable, Equatable {
    public var headline: String?
    public var body: String?

    public init(headline: String? = nil, body: String? = nil) {
        self.headline = headline
        self.body = body
    }

    /// The parts of `edited` that differ from `suggested`; an empty headline counts as unchanged.
    public init(edited: MergeCommitMessage, suggested: MergeCommitMessage?) {
        guard let suggested else { return }
        let headline = edited.headline.trimmingCharacters(in: .whitespacesAndNewlines)
        self.headline = headline.isEmpty || headline == suggested.headline ? nil : headline
        self.body = edited.body == suggested.body ? nil : edited.body
    }
}
