import Foundation
import Observation
import Platform
import SylvraCore

/// Where a branch is checked out on this Mac, in the user's own clone: its main folder or one of its worktrees.
public struct LocalCheckout: Equatable, Sendable {
    public let path: String
    /// A worktree of the clone, not its main folder.
    public let isWorktree: Bool

    public init(path: String, isWorktree: Bool) {
        self.path = path
        self.isWorktree = isWorktree
    }
}

/// Which branches the user has checked out locally, per repository (for the inbox): read from
/// `git worktree list` of the user's clone, refreshed with the inbox. Sylvra's own worktrees are left out.
@Observable @MainActor
public final class LocalCheckoutsModel {
    /// The checkouts of one repository (`owner/name`), by branch.
    public typealias Reader = @Sendable (_ owner: String, _ name: String) async -> [String: LocalCheckout]

    private var byRepository: [String: [String: LocalCheckout]] = [:]
    @ObservationIgnored private let read: Reader

    public init(read: @escaping Reader) {
        self.read = read
    }

    /// Reads the user's clones with git. Where a repository's clone is (or that there is none) is looked up once
    /// in a while only: the search runs git in many folders and may ask Spotlight.
    public convenience init(locator: RepositoryLocator = RepositoryLocator(), git: GitRunner = GitRunner()) {
        let storage = CheckoutService.defaultStorageRoot
        let clones = CloneCache { owner, name in await locator.localClone(owner: owner, name: name) }
        self.init { owner, name in
            guard let clone = await clones.clone(owner: owner, name: name),
                let list = try? await git.run(["worktree", "list", "--porcelain"], in: clone)
            else { return [:] }
            return Self.usersOwn(Self.checkouts(inPorcelain: list), storageRoot: storage)
        }
    }

    public func checkout(of id: PullRequestID, branch: String) -> LocalCheckout? {
        byRepository["\(id.owner)/\(id.repository)"]?[branch]
    }

    /// Reads the checkouts of these pull requests' repositories again (one `git` call per repository).
    public func refresh(for pullRequests: [PullRequestID]) async {
        let repositories = Set(pullRequests.map { RepositoryKey(owner: $0.owner, name: $0.repository) })
        for repository in repositories {
            let checkouts = await read(repository.owner, repository.name)
            // A cancelled read finds nothing: keep what is known (a newer refresh takes over).
            guard !Task.isCancelled else { return }
            byRepository["\(repository.owner)/\(repository.name)"] = checkouts
        }
    }

    private struct RepositoryKey: Hashable {
        let owner: String
        let name: String
    }

    /// Branch → checkout from `git worktree list --porcelain`; the first entry is the clone's main folder. A
    /// worktree whose folder is gone (`prunable`, until `git worktree prune`) is left out.
    nonisolated static func checkouts(inPorcelain list: String) -> [String: LocalCheckout] {
        var result: [String: LocalCheckout] = [:]
        for (index, entry) in list.components(separatedBy: "\n\n").enumerated() {
            let lines = entry.split(separator: "\n")
            guard let path = lines.first(where: { $0.hasPrefix("worktree ") })?.dropFirst("worktree ".count),
                let branch = lines.first(where: { $0.hasPrefix("branch refs/heads/") })?
                    .dropFirst("branch refs/heads/".count),
                !lines.contains(where: { $0.hasPrefix("prunable") })
            else { continue }
            result[String(branch)] = LocalCheckout(path: String(path), isWorktree: index > 0)
        }
        return result
    }

    /// Leaves out Sylvra's own worktrees (under its storage folder), paths compared resolved.
    nonisolated static func usersOwn(_ checkouts: [String: LocalCheckout], storageRoot: URL) -> [String: LocalCheckout]
    {
        let storage = CheckoutService.canonical(storageRoot.path) + "/"
        return checkouts.filter { !CheckoutService.canonical($0.value.path).hasPrefix(storage) }
    }
}

/// The user's clone per repository, as `lookup` finds it (`RepositoryLocator`), kept for a while (also "no clone").
actor CloneCache {
    typealias Lookup = @Sendable (_ owner: String, _ name: String) async -> URL?
    private let lookup: Lookup
    private var found: [String: (clone: URL?, at: Date)] = [:]
    /// A clone made or moved meanwhile shows up after this long.
    private static let lifetime: TimeInterval = 15 * 60

    init(lookup: @escaping Lookup) {
        self.lookup = lookup
    }

    func clone(owner: String, name: String, now: Date = .now) async -> URL? {
        let key = "\(owner)/\(name)"
        if let entry = found[key], now.timeIntervalSince(entry.at) < Self.lifetime { return entry.clone }
        let clone = await lookup(owner, name)
        // A cancelled search finds nothing, which says nothing about the clone.
        if !Task.isCancelled { found[key] = (clone, now) }
        return clone
    }
}
