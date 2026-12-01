import Foundation
import Platform
import SylvraCore
import Testing

@testable import FeatureOpenInIDE

struct GitHubRemoteTests {
    @Test(arguments: [
        "git@github.com:mduu/sylvra.git", "https://github.com/mduu/sylvra", "https://github.com/mduu/sylvra.git",
        "ssh://git@github.com/mduu/sylvra.git",
    ])
    func parsesRemote(url: String) throws {
        let parsed = try #require(GitHubRemote.ownerAndName(from: url))
        #expect(parsed.owner == "mduu" && parsed.name == "sylvra")
    }

    @Test func rejectsOtherHosts() {
        #expect(GitHubRemote.ownerAndName(from: "git@gitlab.com:a/b.git") == nil)
    }
}

struct IDETests {
    let project = URL(fileURLWithPath: "/p")
    let file = URL(fileURLWithPath: "/p/A.swift")

    @Test func launcherArguments() {
        #expect(
            IDE.rider.launcherArguments(project: project, file: file, line: 4) == ["/p", "--line", "4", "/p/A.swift"])
        #expect(
            IDE.vsCode.launcherArguments(project: project, file: file, line: 4) == ["/p", "--goto", "/p/A.swift:4"])
        #expect(IDE.xcode.launcherArguments(project: project, file: file, line: nil) == ["/p/A.swift"])
        #expect(IDE.rider.launcherArguments(project: project, file: nil, line: nil) == ["/p"])
    }

    @Test func detectsProjectFiles() throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: "sylvra-detect-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        FileManager.default.createFile(atPath: directory.appending(path: "App.sln").path, contents: nil)
        try FileManager.default.createDirectory(
            at: directory.appending(path: "App.xcodeproj"), withIntermediateDirectories: true)

        #expect(ProjectDetector.project(in: directory, for: .rider).lastPathComponent == "App.sln")
        #expect(ProjectDetector.project(in: directory, for: .xcode).lastPathComponent == "App.xcodeproj")
        #expect(ProjectDetector.project(in: directory, for: .vsCode) == directory)
    }
}

/// Uses real git with a local "origin" that has a `pull/7/head` ref.
struct CheckoutServiceTests {
    let git = GitRunner()

    // swiftlint:disable:next large_tuple
    private func makeFixture() async throws -> (root: URL, clone: URL, service: CheckoutService) {
        let root = FileManager.default.temporaryDirectory.appending(path: "sylvra-checkout-\(UUID().uuidString)")
        let origin = root.appending(path: "origin")
        let clone = root.appending(path: "Dev/billing")
        try FileManager.default.createDirectory(at: origin, withIntermediateDirectories: true)
        try await git.run(["init", "--quiet", "-b", "main"], in: origin)
        try await git.run(
            ["-c", "user.name=T", "-c", "user.email=t@e", "commit", "--quiet", "--allow-empty", "-m", "base"],
            in: origin)
        try await git.run(
            ["-c", "user.name=T", "-c", "user.email=t@e", "commit", "--quiet", "--allow-empty", "-m", "pr"], in: origin)
        try await git.run(["update-ref", "refs/pull/7/head", "HEAD"], in: origin)
        try await git.run(["reset", "--quiet", "--hard", "HEAD~1"], in: origin)
        try await git.run(["clone", "--quiet", origin.path, clone.path])
        // Make the clone look like a GitHub clone for the locator, but keep fetching from the local origin.
        try await git.run(["remote", "set-url", "origin", "git@github.com:acme/billing.git"], in: clone)
        try await git.run(["config", "url.\(origin.path).insteadOf", "git@github.com:acme/billing.git"], in: clone)
        let locator = RepositoryLocator(git: git, roots: [root.appending(path: "Dev")], search: nil)
        let service = CheckoutService(git: git, locator: locator, storageRoot: root.appending(path: "Support"))
        return (root, clone, service)
    }

    let id = PullRequestID(owner: "acme", repository: "billing", number: 7)

    @Test func checksOutWorktreeWithoutTouchingClone() async throws {
        let (root, clone, service) = try await makeFixture()
        defer { try? FileManager.default.removeItem(at: root) }

        let worktree = try await service.prepareWorktree(for: id, branch: nil)
        #expect(try await git.run(["log", "-1", "--format=%s"], in: worktree) == "pr")
        #expect(try await git.currentBranch(clone) == "main")
        // Second call re-uses the stable path.
        #expect(try await service.prepareWorktree(for: id, branch: nil) == worktree)
    }

    /// Regression: Rider, keeping the review project open, wrote `.idea` into the folder again after the worktree
    /// was removed, and `git worktree add` refused: "already exists". Its settings are kept.
    @Test func checksOutIntoAFolderAnIDELeftBehind() async throws {
        let (root, _, service) = try await makeFixture()
        defer { try? FileManager.default.removeItem(at: root) }
        let folder = service.worktreePath(for: id)
        try FileManager.default.createDirectory(at: folder.appending(path: ".idea"), withIntermediateDirectories: true)
        try "<project/>".write(to: folder.appending(path: ".idea/workspace.xml"), atomically: true, encoding: .utf8)

        let worktree = try await service.prepareWorktree(for: id, branch: nil)
        #expect(try await git.run(["log", "-1", "--format=%s"], in: worktree) == "pr")
        #expect(
            try String(contentsOf: worktree.appending(path: ".idea/workspace.xml"), encoding: .utf8) == "<project/>")
    }

    /// Rider's settings next to a solution in a subfolder the checkout has too are put back inside it; what the
    /// checkout replaced is discarded (to the Trash in the app), empty folders just go.
    @Test func putsLeftoversBackInsideFoldersTheCheckoutHasToo() throws {
        let root = FileManager.default.temporaryDirectory.appending(path: "sylvra-leftovers-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: root) }
        let leftovers = root.appending(path: "aside")
        let worktree = root.appending(path: "worktree")
        for folder in [leftovers.appending(path: "App/.idea/.idea.App.slnx"), worktree.appending(path: "App")] {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        }
        try "settings".write(
            to: leftovers.appending(path: "App/.idea/.idea.App.slnx/workspace.xml"), atomically: true, encoding: .utf8)
        try "old".write(to: leftovers.appending(path: "App/Program.cs"), atomically: true, encoding: .utf8)
        try "new".write(to: worktree.appending(path: "App/Program.cs"), atomically: true, encoding: .utf8)

        var discarded: [URL] = []
        CheckoutService.putBack(leftovers, into: worktree) { discarded.append($0) }
        #expect(
            try String(contentsOf: worktree.appending(path: "App/.idea/.idea.App.slnx/workspace.xml"), encoding: .utf8)
                == "settings")
        #expect(try String(contentsOf: worktree.appending(path: "App/Program.cs"), encoding: .utf8) == "new")
        #expect(discarded == [leftovers])

        // Nothing replaced: the empty folders left behind go without a trip to the Trash.
        let empty = root.appending(path: "empty")
        try FileManager.default.createDirectory(at: empty.appending(path: "App"), withIntermediateDirectories: true)
        CheckoutService.putBack(empty, into: worktree) { discarded.append($0) }
        #expect(discarded.count == 1 && !FileManager.default.fileExists(atPath: empty.path))
    }

    @Test func opensTheUsersOwnCheckoutOfTheBranchInstead() async throws {
        let (root, clone, service) = try await makeFixture()
        defer { try? FileManager.default.removeItem(at: root) }
        try await git.run(["fetch", "--quiet", "origin", "pull/7/head"], in: clone)
        try await git.run(["branch", "feature/invoice", "FETCH_HEAD"], in: clone)
        let checkout = root.appending(path: "Dev/billing-invoice")
        try await git.run(["worktree", "add", "--quiet", checkout.path, "feature/invoice"], in: clone)

        let opened = try await service.prepareWorktree(for: id, branch: "feature/invoice")
        #expect(CheckoutService.canonical(opened.path) == CheckoutService.canonical(checkout.path))
        // Nothing of Sylvra's was created.
        #expect(!FileManager.default.fileExists(atPath: service.worktreePath(for: id).path))
    }

    @Test func aBranchBehindThePullRequestGetsAReviewWorktree() async throws {
        let (root, clone, service) = try await makeFixture()
        defer { try? FileManager.default.removeItem(at: root) }
        // Checked out, but without the PR's latest commit (someone pushed since).
        try await git.run(["checkout", "--quiet", "-b", "feature/invoice"], in: clone)

        let opened = try await service.prepareWorktree(for: id, branch: "feature/invoice")
        #expect(opened == service.worktreePath(for: id))
        #expect(try await git.run(["log", "-1", "--format=%s"], in: opened) == "pr")
    }

    @Test func findsTheWorktreeOfABranch() {
        let list = """
            worktree /Users/me/Dev/billing
            HEAD abc
            branch refs/heads/main

            worktree /Users/me/Dev/billing-invoice
            HEAD def
            branch refs/heads/feature/invoice

            worktree /Users/me/Library/Sylvra/worktrees/acme/billing
            HEAD 123
            detached
            """
        #expect(
            CheckoutService.worktree(withBranch: "feature/invoice", inPorcelain: list)
                == "/Users/me/Dev/billing-invoice")
        #expect(CheckoutService.worktree(withBranch: "main", inPorcelain: list) == "/Users/me/Dev/billing")
        #expect(CheckoutService.worktree(withBranch: "feature", inPorcelain: list) == nil)
    }

    @Test func mainCloneRequiresConfirmationWhenDirty() async throws {
        let (root, clone, service) = try await makeFixture()
        defer { try? FileManager.default.removeItem(at: root) }
        FileManager.default.createFile(atPath: clone.appending(path: "wip.txt").path, contents: Data("x".utf8))

        await #expect(throws: CheckoutError.self) {
            _ = try await service.prepareMainClone(for: id, stashChanges: false)
        }
        let result = try await service.prepareMainClone(for: id, stashChanges: true)
        #expect(result.previousBranch == "main")
        #expect(try await git.currentBranch(clone) == "review/pr-7")
        #expect(try await git.run(["stash", "list"], in: clone).contains("Sylvra: before reviewing"))
    }
}

@MainActor
struct OpenInIDEModelTests {
    struct DirtyCheckout: CheckoutPreparing {
        func prepareWorktree(for id: PullRequestID, branch: String?) async throws -> URL {
            URL(fileURLWithPath: "/tmp/w")
        }
        func prepareMainClone(for id: PullRequestID, stashChanges: Bool) async throws -> (
            clone: URL, previousBranch: String?
        ) {
            if !stashChanges { throw CheckoutError.dirtyWorkingTree(URL(fileURLWithPath: "/tmp/c")) }
            return (URL(fileURLWithPath: "/tmp/c"), "main")
        }
    }

    private func defaults() -> UserDefaults {
        let name = "sylvra-tests-\(UUID().uuidString)"
        return UserDefaults(suiteName: name)!
    }

    let id = PullRequestID(owner: "acme", repository: "billing", number: 7)

    @Test func remembersIDEPerRepository() async {
        let model = OpenInIDEModel(checkout: DemoCheckout(), opener: DemoIDEOpener(), defaults: defaults())
        #expect(model.preferredIDE(for: id) == .rider)
        await model.open(id, in: .xcode)
        #expect(model.preferredIDE(for: id) == .xcode)
        #expect(model.status == .done("Opened in Xcode"))
    }

    @Test func asksBeforeStashing() async {
        let model = OpenInIDEModel(checkout: DirtyCheckout(), opener: DemoIDEOpener(), defaults: defaults())
        model.setCheckoutTarget(.mainClone, for: id)
        await model.open(id)
        #expect(model.stashConfirmation?.pullRequest == id)
        await model.confirmStash()
        #expect(model.stashConfirmation == nil)
        #expect(
            model.status == .done("Opened in Rider — your changes are in a stash named “Sylvra: before reviewing …”"))
    }
}
