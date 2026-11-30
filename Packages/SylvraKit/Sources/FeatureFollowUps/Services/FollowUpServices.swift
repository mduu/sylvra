import Foundation
import SylvraCore

/// Asks a read-only AI agent a question with a structured answer. Implemented by the composition (the app and
/// the command line tool run it through the `AgentProvider` of the AI review): this slice knows no agent.
public protocol FollowUpAnswering: Sendable {
    /// - Parameter directory: the checkout the agent may read.
    /// - Returns: JSON matching `schema`.
    func answer(prompt: String, schema: String, directory: URL?) async throws -> Data
}

/// A Sylvra-managed worktree for one follow-up, on the repository's default branch — never the user's clone,
/// never the worktree of the pull request under review.
public struct FollowUpWorkspace: Hashable, Sendable, Codable {
    public let directory: URL
    /// The commit the worktree started from (the default branch's head).
    public let baseSHA: String

    public init(directory: URL, baseSHA: String) {
        self.directory = directory
        self.baseSHA = baseSHA
    }
}

/// Creates and removes follow-up worktrees (provided by the app, which owns the checkouts).
public protocol FollowUpWorkspacePreparing: Sendable {
    func prepare(repository: RepositoryRef, name: String, baseBranch: String) async throws -> FollowUpWorkspace
    func remove(_ workspace: FollowUpWorkspace) async
}

/// What Sylvra needs to know about a repository on GitHub before it offers to build.
public struct FollowUpRepositoryInfo: Hashable, Sendable {
    public let defaultBranch: String
    /// The signed-in user may push branches.
    public let canPush: Bool

    public init(defaultBranch: String, canPush: Bool) {
        self.defaultBranch = defaultBranch
        self.canPush = canPush
    }
}

/// A pull request or issue that was created.
public struct FollowUpReference: Hashable, Sendable, Codable {
    public let number: Int
    public let url: URL?

    public init(number: Int, url: URL?) {
        self.number = number
        self.url = url
    }
}

/// The writes to GitHub a follow-up can lead to. Each happens on an explicit click only.
public protocol FollowUpPublishing: Sendable {
    func repositoryInfo(_ repository: RepositoryRef) async throws -> FollowUpRepositoryInfo
    /// Opens a draft pull request from `head` (a pushed branch) into `base`.
    func openDraftPullRequest(
        in repository: RepositoryRef, draft: FollowUpText.Draft, head: String, base: String
    ) async throws -> FollowUpReference
    func createIssue(in repository: RepositoryRef, draft: FollowUpText.Draft) async throws -> FollowUpReference
    /// Whether a pull request was merged (`true`), closed without merging (`false`) or is still open (`nil`).
    func pullRequestOutcome(_ number: Int, in repository: RepositoryRef) async throws -> Bool?
}

/// The worktree's content at one moment, as git stores it: what the user reviews and confirms, and what gets
/// pushed — later changes in the worktree don't change it.
public struct FollowUpSnapshot: Hashable, Sendable, Codable {
    /// The git tree with everything in the worktree (new files included).
    public let tree: String
    /// The paths that differ from the worktree's start.
    public let files: [String]

    public init(tree: String, files: [String]) {
        self.tree = tree
        self.files = files
    }
}

/// The local git steps of a follow-up, in its own worktree.
public protocol FollowUpGitRunning: Sendable {
    /// Paths changed since the worktree was created (uncommitted, new, or committed by the session); cheap enough
    /// to ask while the session runs.
    func changedFiles(in workspace: FollowUpWorkspace) async throws -> [String]
    /// The worktree's content right now.
    func snapshot(in workspace: FollowUpWorkspace) async throws -> FollowUpSnapshot
    /// The snapshot's changes as a unified diff against the worktree's start.
    func diff(of snapshot: FollowUpSnapshot, in workspace: FollowUpWorkspace) async throws -> String
    /// Commits exactly the snapshot (on top of what the session committed) and pushes it to a new branch
    /// `<branchPrefix>-<commit>` on `origin`, without a local branch. Returns the branch.
    func publish(
        _ snapshot: FollowUpSnapshot, in workspace: FollowUpWorkspace, branchPrefix: String, message: String
    ) async throws -> String
}
