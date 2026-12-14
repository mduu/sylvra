import Foundation
import Platform
import SylvraCore

// MARK: - Repositories as context for the AI chat (see specs/architecture.md §9.2)

/// A repository checked out for the chat to read: its default branch's head.
public struct ContextCheckout: Sendable, Equatable {
    public let worktree: URL
    public let branch: String
    public let revision: String
}

extension CheckoutService {
    /// Fetched again when older than this (on attaching it to a chat).
    public static let contextMaxAge: TimeInterval = 60 * 60

    /// `context-worktrees/<owner>/<repo>`.
    public func contextWorktreePath(owner: String, repository: String) -> URL {
        worktreePath(for: PullRequestID(owner: owner, repository: repository, number: 0), purpose: .context)
    }

    /// A worktree of `owner/repository` at the head of its default branch, detached, in the user's clone or in a
    /// shallow cache clone — never the user's working copy. `maxAge`: fetches again when the last fetch is older
    /// (`nil`: only when there is no worktree yet). Records the use, so the cleanup keeps it for a week.
    public func prepareContextWorktree(owner: String, repository: String, maxAge: TimeInterval? = contextMaxAge)
        async throws -> ContextCheckout
    {
        guard Self.isSafeName(owner), !owner.contains("/") else { throw CheckoutError.invalidName(owner) }
        guard Self.isSafeName(repository), !repository.contains("/") else {
            throw CheckoutError.invalidName(repository)
        }
        return try await RepositoryLocks.shared.withLock("\(owner)/\(repository)") {
            let id = PullRequestID(owner: owner, repository: repository, number: 0)
            let worktree = contextWorktreePath(owner: owner, repository: repository)
            let registry = WorktreeRegistry(storageRoot: storageRoot)
            let known = await registry.records().first { $0.path == worktree.path }
            await detachFromOtherClone(worktree, id: id)
            let exists = FileManager.default.fileExists(atPath: worktree.appending(path: ".git").path)
            let isStale = maxAge.map { Date.now.timeIntervalSince(known?.fetchedAt ?? .distantPast) > $0 } ?? false
            if exists, !isStale, let branch = known?.branch, let clonePath = known?.clonePath {
                let revision = try await git.run(["rev-parse", "HEAD"], in: worktree)
                await registry.recordContextUse(
                    path: worktree, clone: URL(fileURLWithPath: clonePath), branch: branch, revision: revision,
                    fetchedAt: known?.fetchedAt)
                return ContextCheckout(worktree: worktree, branch: branch, revision: revision)
            }
            let clone = try await contextClone(for: id)
            let branch = try await defaultBranch(in: clone)
            let tracking = "refs/remotes/origin/\(branch)"
            // `--depth` only in Sylvra's own context clone: the user's clone (shallow or not) keeps its history.
            let isOwnClone = clone.path == contextClonePath(for: id).path
            try await git.run(
                ["fetch", "--quiet"] + (isOwnClone ? ["--depth", "1"] : [])
                    + ["origin", "+refs/heads/\(branch):\(tracking)"], in: clone)
            let head = try await git.run(["rev-parse", "--verify", "\(tracking)^{commit}"], in: clone)
            if exists {
                try await git.run(["checkout", "--quiet", "--force", "--detach", head], in: worktree)
            } else {
                try FileManager.default.createDirectory(
                    at: worktree.deletingLastPathComponent(), withIntermediateDirectories: true)
                try await git.run(["worktree", "prune"], in: clone)
                try await git.run(["worktree", "add", "--quiet", "--detach", worktree.path, head], in: clone)
            }
            await registry.recordContextUse(
                path: worktree, clone: clone, branch: branch, revision: head, fetchedAt: .now)
            return ContextCheckout(worktree: worktree, branch: branch, revision: head)
        }
    }

    /// A context worktree of Sylvra's clone is removed (it is read-only: nothing to keep) once the user has a
    /// clone of their own, so it is created again there and the shallow clone can go.
    private func detachFromOtherClone(_ worktree: URL, id: PullRequestID) async {
        guard let owning = WorktreeCleaner.clone(ofWorktree: worktree),
            let local = await locator.localClone(owner: id.owner, name: id.repository),
            Self.canonical(owning) != Self.canonical(local.path)
        else { return }
        let owningURL = URL(fileURLWithPath: owning)
        _ = try? await git.run(["worktree", "remove", "--force", worktree.path], in: owningURL)
        try? FileManager.default.removeItem(at: worktree)
        _ = try? await git.run(["worktree", "prune"], in: owningURL)
    }

    /// Sylvra's clone for context only: shallow and blobless, apart from `repos/` so pull requests' worktrees
    /// never get a clone without history. Removed by `WorktreeCleaner` once no worktree uses it.
    func contextClonePath(for id: PullRequestID) -> URL {
        storageRoot.appending(path: "context-repos/\(id.owner)/\(id.repository)")
    }

    /// The user's clone, else Sylvra's context clone (created on first use).
    private func contextClone(for id: PullRequestID) async throws -> URL {
        if let local = await locator.localClone(owner: id.owner, name: id.repository) { return local }
        let cache = contextClonePath(for: id)
        if !FileManager.default.fileExists(atPath: cache.appending(path: ".git").path) {
            try FileManager.default.createDirectory(
                at: cache.deletingLastPathComponent(), withIntermediateDirectories: true)
            try await git.run([
                "clone", "--quiet", "--filter=blob:none", "--depth", "1", "--no-checkout",
                "https://github.com/\(id.owner)/\(id.repository).git", cache.path,
            ])
        }
        return cache
    }

    /// The remote's default branch (`ref: refs/heads/main\tHEAD`), checked like any name passed to git.
    private func defaultBranch(in clone: URL) async throws -> String {
        let output = try await git.run(["ls-remote", "--symref", "origin", "HEAD"], in: clone)
        guard let branch = Self.defaultBranch(fromSymref: output), Self.isSafeName(branch) else {
            throw CheckoutError.invalidName(output)
        }
        return branch
    }

    nonisolated static func defaultBranch(fromSymref output: String) -> String? {
        output.split(separator: "\n").lazy.compactMap { line -> String? in
            guard line.hasPrefix("ref: refs/heads/"), line.hasSuffix("\tHEAD") else { return nil }
            return String(line.dropFirst("ref: refs/heads/".count).dropLast("\tHEAD".count))
        }.first
    }
}

extension WorktreeRegistry {
    func recordContextUse(path: URL, clone: URL, branch: String, revision: String, fetchedAt: Date?, now: Date = .now)
        async
    {
        await recordUse(path: path, purpose: .context, pullRequest: nil, clone: clone, now: now)
        await update { records in
            guard let index = records.firstIndex(where: { $0.path == path.path }) else { return }
            records[index].branch = branch
            records[index].revision = revision
            records[index].fetchedAt = fetchedAt
        }
    }
}
