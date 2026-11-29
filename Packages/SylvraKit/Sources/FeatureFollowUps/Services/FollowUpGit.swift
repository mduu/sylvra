import Foundation
import Platform

/// Runs git in a follow-up's worktree: what changed, and — on the user's click — branch, commit and push, so the
/// pull request can be opened. Git is only the tool that places the pull request: there is no staging, commit or
/// branch UI (see AGENTS.md, product rule 5). Arguments are arrays; nothing from GitHub or the agent is run.
public struct FollowUpGit: FollowUpGitRunning {
    private let git: GitRunner

    public init(git: GitRunner = GitRunner()) {
        self.git = git
    }

    public func changedFiles(in workspace: FollowUpWorkspace) async throws -> [String] {
        // Against the worktree's start, so files a session committed (although asked not to) count as well.
        let tracked = try await git.run(["diff", "--name-only", workspace.baseSHA], in: workspace.directory)
        let untracked = try await git.run(
            ["ls-files", "--others", "--exclude-standard"], in: workspace.directory)
        var files: [String] = []
        for path in (tracked + "\n" + untracked).split(separator: "\n").map(String.init)
        where !files.contains(path) {
            files.append(path)
        }
        return files
    }

    public func diff(in workspace: FollowUpWorkspace) async throws -> String {
        // New files only show in a diff once git knows them (intent to add: nothing is staged).
        try await git.run(["add", "--intent-to-add", "--", "."], in: workspace.directory)
        return try await git.run(
            ["diff", "--no-color", "--no-ext-diff", workspace.baseSHA], in: workspace.directory)
    }

    public func publish(_ workspace: FollowUpWorkspace, branch: String, message: String) async throws {
        let directory = workspace.directory
        try await git.run(["add", "--all"], in: directory)
        if try await !git.run(["status", "--porcelain"], in: directory).isEmpty {
            try await git.run(["commit", "--quiet", "--message", message], in: directory)
        }
        // From the detached head straight to the remote branch: no local branch or upstream entry is left in the
        // clone the worktree belongs to (often the user's own).
        try await git.run(["push", "--quiet", "origin", "HEAD:refs/heads/\(branch)"], in: directory)
    }
}
