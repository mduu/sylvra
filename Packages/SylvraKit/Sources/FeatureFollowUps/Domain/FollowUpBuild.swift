import Foundation
import SylvraCore

/// Building one follow-up as its own pull request (see specs/followups.md §6). Every step after the first is
/// the user's: the session is theirs, and the pull request opens on their click.
public struct FollowUpBuild: Codable, Hashable, Sendable {
    public enum Phase: Codable, Hashable, Sendable {
        /// The worktree on the default branch is being prepared.
        case preparing
        /// The agent session is open; the user drives it.
        case inSession
        /// Branch, commit, push and the draft pull request, after the user's click.
        case publishing
        case opened(FollowUpReference)
    }

    public var phase: Phase
    public var workspace: FollowUpWorkspace?
    /// The branch the pull request goes into (the repository's default branch).
    public var baseBranch: String
    /// Files the session changed so far.
    public var changedFiles: [String] = []
    /// What went wrong last (the build stays where it was).
    public var error: String?

    public init(phase: Phase, workspace: FollowUpWorkspace? = nil, baseBranch: String) {
        self.phase = phase
        self.workspace = workspace
        self.baseBranch = baseBranch
    }

    /// The steps as the card shows them.
    public static let steps = ["Worktree", "Agent session", "Review", "Pull request"]

    /// Index of the current step in `steps`.
    public var step: Int {
        switch phase {
        case .preparing: 0
        case .inSession: changedFiles.isEmpty ? 1 : 2
        case .publishing, .opened: 3
        }
    }

    public var isFinished: Bool {
        if case .opened = phase { return true }
        return false
    }
}

/// A pull request or an issue about to be created: shown for confirmation, with editable text.
public struct FollowUpPublication: Identifiable, Hashable, Sendable {
    public enum Kind: Hashable, Sendable { case pullRequest, issue }

    public let kind: Kind
    public let followUp: FollowUp
    public let pullRequest: PullRequestID
    public var draft: FollowUpText.Draft

    public var id: String { "\(kind)-\(followUp.id)" }
}

/// The changes of a build, for the user to read before the pull request opens.
public struct FollowUpChanges: Identifiable, Hashable, Sendable {
    public let followUp: FollowUp
    public let pullRequest: PullRequestID
    public let files: [String]
    public let diff: String

    public var id: String { followUp.id }
}
