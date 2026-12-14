import Foundation
import Platform
import SylvraCore
import Testing

@testable import FeatureOpenInIDE

/// Real git with a local "origin": a repository given to the chat as context is a worktree of its default branch,
/// fetched again when stale, listed and cleaned up like the others — and the user's clone stays as it is.
struct ContextWorktreeTests {
    let git = GitRunner()

    // swiftlint:disable:next large_tuple
    private func makeFixture() async throws -> (root: URL, origin: URL, clone: URL, service: CheckoutService) {
        let root = FileManager.default.temporaryDirectory.appending(path: "sylvra-context-\(UUID().uuidString)")
        let origin = root.appending(path: "origin")
        let clone = root.appending(path: "Dev/shared-kit")
        try FileManager.default.createDirectory(at: origin, withIntermediateDirectories: true)
        try await git.run(["init", "--quiet", "-b", "main"], in: origin)
        try await commit("base", in: origin)
        try await git.run(["clone", "--quiet", origin.path, clone.path])
        try await git.run(["remote", "set-url", "origin", "git@github.com:acme/shared-kit.git"], in: clone)
        try await git.run(["config", "url.\(origin.path).insteadOf", "git@github.com:acme/shared-kit.git"], in: clone)
        try await git.run(["checkout", "--quiet", "-b", "feature/mine"], in: clone)
        try await commit("newer", in: origin)
        let locator = RepositoryLocator(git: git, roots: [root.appending(path: "Dev")], search: nil)
        let service = CheckoutService(git: git, locator: locator, storageRoot: root.appending(path: "Support"))
        return (root, origin, clone, service)
    }

    private func commit(_ message: String, in directory: URL) async throws {
        try await git.run(
            ["-c", "user.name=T", "-c", "user.email=t@e", "commit", "--quiet", "--allow-empty", "-m", message],
            in: directory)
    }

    @Test func checksOutTheDefaultBranchAndFetchesAgainWhenStale() async throws {
        let (root, origin, clone, service) = try await makeFixture()
        defer { try? FileManager.default.removeItem(at: root) }

        let first = try await service.prepareContextWorktree(owner: "acme", repository: "shared-kit")
        #expect(first.worktree.path.hasSuffix("Support/context-worktrees/acme/shared-kit"))
        #expect(first.branch == "main")
        #expect(try await git.run(["log", "-1", "--format=%s"], in: first.worktree) == "newer")
        #expect(try await git.currentBranch(clone) == "feature/mine")
        #expect(try await git.run(["rev-parse", "--is-shallow-repository"], in: clone) == "false")
        let records = await WorktreeRegistry(storageRoot: root.appending(path: "Support")).records()
        #expect(records.map(\.purpose) == [.context])
        #expect(records.first?.repository == "acme/shared-kit")
        #expect(records.first?.branch == "main" && records.first?.revision == first.revision)
        #expect(records.first?.fetchedAt != nil)

        // A later turn of the chat doesn't fetch; attaching it again after it went stale does.
        try await commit("latest", in: origin)
        let reused = try await service.prepareContextWorktree(owner: "acme", repository: "shared-kit", maxAge: nil)
        #expect(reused.revision == first.revision)
        let refreshed = try await service.prepareContextWorktree(owner: "acme", repository: "shared-kit", maxAge: 0)
        #expect(try await git.run(["log", "-1", "--format=%s"], in: refreshed.worktree) == "latest")
    }

    @Test func contextClonesLiveApartFromPullRequestClonesAndGoWhenUnused() async throws {
        let root = FileManager.default.temporaryDirectory.appending(path: "sylvra-context-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: root) }
        let service = CheckoutService(storageRoot: root)
        let id = PullRequestID(owner: "acme", repository: "kit", number: 0)
        // A shallow clone for context must never be the one pull requests' worktrees use.
        #expect(service.contextClonePath(for: id) != service.cacheClonePath(for: id))
        try FileManager.default.createDirectory(
            at: service.contextClonePath(for: id).appending(path: ".git"), withIntermediateDirectories: true)
        let removed = await WorktreeCleaner(storageRoot: root).removeUnusedCacheClones()
        #expect(removed == ["acme/kit"])
        #expect(!FileManager.default.fileExists(atPath: service.contextClonePath(for: id).path))
    }

    @Test func unsafeNamesAreRefused() async throws {
        let service = CheckoutService(storageRoot: FileManager.default.temporaryDirectory)
        await #expect(throws: CheckoutError.self) {
            try await service.prepareContextWorktree(owner: "--upload-pack=x", repository: "kit")
        }
        await #expect(throws: CheckoutError.self) {
            try await service.prepareContextWorktree(owner: "acme", repository: "../kit")
        }
    }

    @Test func theDefaultBranchIsReadFromTheRemotesHead() {
        let output = "ref: refs/heads/develop\tHEAD\n4f2c9e1a7b\tHEAD"
        #expect(CheckoutService.defaultBranch(fromSymref: output) == "develop")
        #expect(CheckoutService.defaultBranch(fromSymref: "4f2c9e1a7b\tHEAD") == nil)
    }

    @Test func aContextWorktreeGoesOnlyAfterAWeekUnused() {
        let record = WorktreeRecord(
            path: "/s/context-worktrees/acme/kit", purpose: .context, pullRequest: nil, clonePath: nil,
            createdAt: .distantPast, lastUsedAt: .now.addingTimeInterval(-8 * 86_400))
        #expect(WorktreeCleaner.reason(for: record, isOpen: false) == .unused)
        var recent = record
        recent.lastUsedAt = .now
        #expect(WorktreeCleaner.reason(for: recent, isOpen: false) == nil)
        #expect(record.repository == "acme/kit")
    }
}
