import Foundation
import Platform

/// Runs git in a follow-up's worktree: what changed, and — on the user's click — commit and push, so the pull
/// request can be opened. Git is only the tool that places the pull request: there is no staging, commit or
/// branch UI (see AGENTS.md, product rule 5). Arguments are arrays; nothing from GitHub or the agent is run.
public struct FollowUpGit: FollowUpGitRunning {
    private let git: GitRunner

    public init(git: GitRunner = GitRunner()) {
        self.git = git
    }

    public func changedFiles(in workspace: FollowUpWorkspace) async throws -> [String] {
        // Against the worktree's start, so files a session committed (although asked not to) count as well.
        // `-z`: paths as they are, not quoted and escaped (non-ASCII names).
        let tracked = try await git.run(["diff", "--name-only", "-z", workspace.baseSHA], in: workspace.directory)
        let untracked = try await git.run(
            ["ls-files", "-z", "--others", "--exclude-standard"], in: workspace.directory)
        return Self.paths(tracked + "\0" + untracked)
    }

    public func snapshot(in workspace: FollowUpWorkspace) async throws -> FollowUpSnapshot {
        let directory = workspace.directory
        // Everything in the worktree, new files included, as one tree: its id covers every byte (binary files
        // too), and what is shown and later pushed is read from it, never from files that may still change.
        try await git.run(["add", "--all"], in: directory)
        let tree = try await git.run(["write-tree"], in: directory)
        let files = try await git.run(
            ["diff-tree", "-r", "--name-only", "-z", workspace.baseSHA, tree], in: directory)
        return FollowUpSnapshot(tree: tree, files: Self.paths(files))
    }

    public func diff(of snapshot: FollowUpSnapshot, in workspace: FollowUpWorkspace) async throws -> String {
        try await git.run(
            ["diff", "--no-color", "--no-ext-diff", workspace.baseSHA, snapshot.tree], in: workspace.directory)
    }

    public func publish(
        _ snapshot: FollowUpSnapshot, in workspace: FollowUpWorkspace, branchPrefix: String, message: String
    ) async throws -> String {
        let directory = workspace.directory
        let head = try await git.run(["rev-parse", "HEAD"], in: directory)
        let commit: String
        if try await git.run(["rev-parse", "\(head)^{tree}"], in: directory) == snapshot.tree {
            // The session committed everything itself: pushed as it is.
            commit = head
        } else {
            // Exactly the tree the user confirmed, on top of what the session committed; the worktree and its
            // head stay as they are.
            let signs = (try? await git.run(["config", "--type=bool", "--get", "commit.gpgSign"], in: directory))
            commit = try await git.run(
                ["commit-tree"] + (signs == "true" ? ["-S"] : []) + [snapshot.tree, "-p", head, "-m", message],
                in: directory)
        }
        // A branch of its own per commit, so building again after a closed pull request never meets the old
        // branch. Pushed from the commit straight to the remote branch: no local branch or upstream entry is
        // left in the clone the worktree belongs to (often the user's own).
        let branch = "\(branchPrefix)-\(commit.prefix(7))"
        try await git.run(["push", "--quiet", "origin", "\(commit):refs/heads/\(branch)"], in: directory)
        return branch
    }

    private static func paths(_ output: String) -> [String] {
        var files: [String] = []
        for path in output.split(separator: "\0").map(String.init) where !path.isEmpty && !files.contains(path) {
            files.append(path)
        }
        return files
    }
}
