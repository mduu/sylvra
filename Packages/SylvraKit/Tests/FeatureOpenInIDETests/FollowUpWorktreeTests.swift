import Foundation
import Platform
import Testing

@testable import FeatureOpenInIDE

/// Real git with a local "origin": follow-up worktrees start on the default branch and never touch the clone.
struct FollowUpWorktreeTests {
    let git = GitRunner()

    // swiftlint:disable:next large_tuple
    private func makeFixture() async throws -> (root: URL, clone: URL, service: CheckoutService) {
        let root = FileManager.default.temporaryDirectory.appending(path: "sylvra-followup-\(UUID().uuidString)")
        let origin = root.appending(path: "origin")
        let clone = root.appending(path: "Dev/billing")
        try FileManager.default.createDirectory(at: origin, withIntermediateDirectories: true)
        try await git.run(["init", "--quiet", "-b", "main"], in: origin)
        try await git.run(
            ["-c", "user.name=T", "-c", "user.email=t@e", "commit", "--quiet", "--allow-empty", "-m", "base"],
            in: origin)
        try await git.run(["clone", "--quiet", origin.path, clone.path])
        try await git.run(["remote", "set-url", "origin", "git@github.com:acme/billing.git"], in: clone)
        try await git.run(["config", "url.\(origin.path).insteadOf", "git@github.com:acme/billing.git"], in: clone)
        // The user works on something else in their clone, and the default branch moved on meanwhile.
        try await git.run(["checkout", "--quiet", "-b", "feature/mine"], in: clone)
        try await git.run(
            ["-c", "user.name=T", "-c", "user.email=t@e", "commit", "--quiet", "--allow-empty", "-m", "newer"],
            in: origin)
        let locator = RepositoryLocator(git: git, roots: [root.appending(path: "Dev")], search: nil)
        let service = CheckoutService(git: git, locator: locator, storageRoot: root.appending(path: "Support"))
        return (root, clone, service)
    }

    @Test func startsOnTheDefaultBranchesHeadInItsOwnWorktree() async throws {
        let (root, clone, service) = try await makeFixture()
        defer { try? FileManager.default.removeItem(at: root) }

        let prepared = try await service.prepareFollowUpWorktree(
            owner: "acme", repository: "billing", name: "run-tests-in-ci", baseBranch: "main")
        #expect(prepared.worktree.path.hasSuffix("Support/followup-worktrees/acme/billing/run-tests-in-ci"))
        #expect(try await git.run(["log", "-1", "--format=%s"], in: prepared.worktree) == "newer")
        #expect(try await git.run(["rev-parse", "HEAD"], in: prepared.worktree) == prepared.baseSHA)
        // Detached, and the user's clone stays on its branch.
        #expect(try await git.currentBranch(prepared.worktree) == nil)
        #expect(try await git.currentBranch(clone) == "feature/mine")
        // Listed with Sylvra's worktrees, so it can be cleaned up.
        let records = await WorktreeRegistry(storageRoot: root.appending(path: "Support")).records()
        #expect(records.map(\.purpose) == [.followUp] && records.first?.repository == "acme/billing")

        // Asked again (Sylvra was restarted): the same worktree with its changes, and the same start.
        try "x".write(to: prepared.worktree.appending(path: "new.txt"), atomically: true, encoding: .utf8)
        let again = try await service.prepareFollowUpWorktree(
            owner: "acme", repository: "billing", name: "run-tests-in-ci", baseBranch: "main")
        #expect(again.worktree == prepared.worktree && again.baseSHA == prepared.baseSHA)
        #expect(FileManager.default.fileExists(atPath: prepared.worktree.appending(path: "new.txt").path))

        await service.removeFollowUpWorktree(prepared.worktree)
        #expect(!FileManager.default.fileExists(atPath: prepared.worktree.path))
        #expect(await WorktreeRegistry(storageRoot: root.appending(path: "Support")).records().isEmpty)
    }

    /// What a session committed in a follow-up worktree no build knows any more is not lost to the cleanup.
    @Test func aCommitInAFollowUpWorktreeCountsAsAChange() async throws {
        let (root, _, service) = try await makeFixture()
        defer { try? FileManager.default.removeItem(at: root) }
        let prepared = try await service.prepareFollowUpWorktree(
            owner: "acme", repository: "billing", name: "run-tests-in-ci", baseBranch: "main")
        let cleaner = WorktreeCleaner(git: git, storageRoot: root.appending(path: "Support"))
        let record = try #require(await cleaner.registry.records().first)
        #expect(await !cleaner.hasChanges(record))

        try await git.run(
            ["-c", "user.name=T", "-c", "user.email=t@e", "commit", "--quiet", "--allow-empty", "-m", "session"],
            in: prepared.worktree)
        #expect(try await git.isClean(prepared.worktree))
        #expect(await cleaner.hasChanges(record))
    }

    @Test func refusesNamesGitCouldMisreadAndPathsOutsideItsFolder() async throws {
        let (root, clone, service) = try await makeFixture()
        defer { try? FileManager.default.removeItem(at: root) }
        await #expect(throws: CheckoutError.invalidName("--upload-pack=x")) {
            try await service.prepareFollowUpWorktree(
                owner: "acme", repository: "billing", name: "ok", baseBranch: "--upload-pack=x")
        }
        await #expect(throws: CheckoutError.invalidName("../../escape")) {
            try await service.prepareFollowUpWorktree(
                owner: "acme", repository: "billing", name: "../../escape", baseBranch: "main")
        }
        #expect(CheckoutService.isSafeName("release/2.x") && !CheckoutService.isSafeName("a b"))
        // Removing only ever touches follow-up worktrees.
        await service.removeFollowUpWorktree(clone)
        #expect(FileManager.default.fileExists(atPath: clone.path))
    }
}
