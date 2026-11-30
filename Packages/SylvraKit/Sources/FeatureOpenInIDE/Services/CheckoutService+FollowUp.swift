import Foundation
import Platform
import SylvraCore

// MARK: - Worktrees for follow-ups (improvements to the repository itself, see specs/followups.md §6)

extension CheckoutService {
    /// `followup-worktrees/<owner>/<repo>/<name>`.
    public func followUpWorktreePath(owner: String, repository: String, name: String) -> URL {
        storageRoot.appending(path: "followup-worktrees/\(owner)/\(repository)/\(name)")
    }

    /// A worktree of its own on the head of `baseBranch` (the repository's default branch), detached — never the
    /// user's working copy, never the worktree of a pull request under review. An existing worktree of that name
    /// is kept with whatever was changed in it. Returns the worktree and the commit it started from.
    public func prepareFollowUpWorktree(
        owner: String, repository: String, name: String, baseBranch: String
    ) async throws -> (worktree: URL, baseSHA: String) {
        guard Self.isSafeName(name), !name.contains("/") else { throw CheckoutError.invalidName(name) }
        guard Self.isSafeName(baseBranch) else { throw CheckoutError.invalidName(baseBranch) }
        return try await RepositoryLocks.shared.withLock("\(owner)/\(repository)") {
            let clone = try await cloneForWorktrees(PullRequestID(owner: owner, repository: repository, number: 0))
            let worktree = followUpWorktreePath(owner: owner, repository: repository, name: name)
            // An explicit refspec, not `FETCH_HEAD`: that file is shared by everything fetching in the clone.
            let tracking = "refs/remotes/origin/\(baseBranch)"
            try await git.run(["fetch", "--quiet", "origin", "+refs/heads/\(baseBranch):\(tracking)"], in: clone)
            let head = try await git.run(["rev-parse", "--verify", "\(tracking)^{commit}"], in: clone)
            let base: String
            if FileManager.default.fileExists(atPath: worktree.appending(path: ".git").path) {
                base = (try? await git.run(["merge-base", "HEAD", head], in: worktree)) ?? head
            } else {
                try FileManager.default.createDirectory(
                    at: worktree.deletingLastPathComponent(), withIntermediateDirectories: true)
                try await git.run(["worktree", "prune"], in: clone)
                try await git.run(["worktree", "add", "--quiet", "--detach", worktree.path, head], in: clone)
                base = head
            }
            await WorktreeRegistry(storageRoot: storageRoot).recordUse(
                path: worktree, purpose: .followUp, pullRequest: nil, clone: clone)
            return (worktree, base)
        }
    }

    /// Removes a follow-up worktree with whatever was changed in it (the pull request is open, or the user
    /// discarded the build). Paths outside the follow-up folder are refused.
    public func removeFollowUpWorktree(_ worktree: URL) async {
        let root = storageRoot.appending(path: "followup-worktrees").path + "/"
        guard worktree.standardizedFileURL.path.hasPrefix(root) else { return }
        let cleaner = WorktreeCleaner(git: git, storageRoot: storageRoot)
        let known = await cleaner.registry.records().first { $0.path == worktree.path }
        let record =
            known
            ?? WorktreeRecord(
                path: worktree.path, purpose: .followUp, pullRequest: nil,
                clonePath: WorktreeCleaner.clone(ofWorktree: worktree), createdAt: .now, lastUsedAt: .now)
        try? await cleaner.remove(record, force: true)
    }

    /// Letters, digits, `.`, `_`, `-` and `/`; no leading `-` (git would read an option), no `..`.
    nonisolated static func isSafeName(_ name: String) -> Bool {
        !name.isEmpty && !name.hasPrefix("-") && !name.contains("..")
            && name.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || "._-/".contains($0)) }
    }
}
