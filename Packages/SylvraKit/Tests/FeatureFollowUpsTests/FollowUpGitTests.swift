import Foundation
import Platform
import Testing

@testable import FeatureFollowUps

/// Real git with a local bare "origin": what a session changed, and branch, commit and push on request.
struct FollowUpGitTests {
    private let git = GitRunner()

    // swiftlint:disable:next large_tuple
    private func makeWorkspace() async throws -> (root: URL, origin: URL, workspace: FollowUpWorkspace) {
        let root = FileManager.default.temporaryDirectory.appending(path: "sylvra-followup-git-\(UUID().uuidString)")
        let origin = root.appending(path: "origin.git")
        let clone = root.appending(path: "clone")
        try FileManager.default.createDirectory(at: origin, withIntermediateDirectories: true)
        try await git.run(["init", "--quiet", "--bare", "-b", "main"], in: origin)
        try await git.run(["clone", "--quiet", origin.path, clone.path])
        try await git.run(["config", "user.name", "T"], in: clone)
        try await git.run(["config", "user.email", "t@e"], in: clone)
        try await git.run(["config", "commit.gpgsign", "false"], in: clone)
        try "lint: true\n".write(to: clone.appending(path: ".lint.yml"), atomically: true, encoding: .utf8)
        try await git.run(["add", "--all"], in: clone)
        try await git.run(["commit", "--quiet", "-m", "base"], in: clone)
        try await git.run(["push", "--quiet", "origin", "HEAD:main"], in: clone)
        let base = try await git.run(["rev-parse", "HEAD"], in: clone)
        try await git.run(["checkout", "--quiet", "--detach", base], in: clone)
        return (root, origin, FollowUpWorkspace(directory: clone, baseSHA: base))
    }

    @Test func changedAndNewFilesShowUpInTheListAndTheDiff() async throws {
        let (root, _, workspace) = try await makeWorkspace()
        defer { try? FileManager.default.removeItem(at: root) }
        let followUpGit = FollowUpGit(git: git)
        #expect(try await followUpGit.changedFiles(in: workspace).isEmpty)

        try "lint: true\nstrict: true\n".write(
            to: workspace.directory.appending(path: ".lint.yml"), atomically: true, encoding: .utf8)
        try "#!/bin/sh\n".write(
            to: workspace.directory.appending(path: "check.sh"), atomically: true, encoding: .utf8)
        #expect(Set(try await followUpGit.changedFiles(in: workspace)) == [".lint.yml", "check.sh"])
        let snapshot = try await followUpGit.snapshot(in: workspace)
        #expect(Set(snapshot.files) == [".lint.yml", "check.sh"])
        let diff = try await followUpGit.diff(of: snapshot, in: workspace)
        #expect(diff.contains("+strict: true") && diff.contains("+#!/bin/sh"))
        #expect(FollowUpDiffView.lines(of: diff).contains(.init(kind: .added, text: "+strict: true")))
        #expect(FollowUpDiffView.lines(of: diff).contains(.init(kind: .file, text: "check.sh")))
        #expect(!FollowUpDiffView.lines(of: diff).contains { $0.text.hasPrefix("index ") })
    }

    @Test func publishingCommitsTheChangesToABranchAndPushesItKeepingTheExecutableBit() async throws {
        let (root, origin, workspace) = try await makeWorkspace()
        defer { try? FileManager.default.removeItem(at: root) }
        let script = workspace.directory.appending(path: "check.sh")
        try "#!/bin/sh\n".write(to: script, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: script.path)

        let followUpGit = FollowUpGit(git: git)
        let snapshot = try await followUpGit.snapshot(in: workspace)
        let branch = try await followUpGit.publish(
            snapshot, in: workspace, branchPrefix: "sylvra/check", message: "Add the check")

        #expect(branch.hasPrefix("sylvra/check-") && branch.count == "sylvra/check-".count + 7)
        #expect(try await git.run(["log", "-1", "--format=%s", branch], in: origin) == "Add the check")
        let tree = try await git.run(["ls-tree", branch, "check.sh"], in: origin)
        #expect(tree.hasPrefix("100755"))
        // The default branch is untouched.
        #expect(try await git.run(["rev-parse", "main"], in: origin) == workspace.baseSHA)
        // Regression: no local branch (and no upstream entry) is left in the clone the worktree belongs to.
        #expect(try await git.run(["branch", "--list", "sylvra/*"], in: workspace.directory).isEmpty)
    }

    /// Regression: content lines that look like header lines (`-- comment` removed) vanished from the review.
    @Test func diffContentThatLooksLikeAHeaderStays() {
        let diff = """
            diff --git a/q.sql b/q.sql
            index 1111111..2222222 100644
            --- a/q.sql
            +++ b/q.sql
            @@ -1,2 +1,2 @@
            --- old comment
            +++ new comment
            """
        let lines = FollowUpDiffView.lines(of: diff)
        #expect(lines.contains(.init(kind: .removed, text: "--- old comment")))
        #expect(lines.contains(.init(kind: .added, text: "+++ new comment")))
        #expect(!lines.contains { $0.text == "--- a/q.sql" || $0.text.hasPrefix("index ") })
    }

    @Test func whatTheSessionCommittedGoesOutAsOneCommit() async throws {
        let (root, origin, workspace) = try await makeWorkspace()
        defer { try? FileManager.default.removeItem(at: root) }
        try "x".write(to: workspace.directory.appending(path: "a.txt"), atomically: true, encoding: .utf8)
        try await git.run(["add", "--all"], in: workspace.directory)
        try await git.run(["commit", "--quiet", "-m", "by the session"], in: workspace.directory)
        let followUpGit = FollowUpGit(git: git)
        #expect(try await followUpGit.changedFiles(in: workspace) == ["a.txt"])

        let branch = try await followUpGit.publish(
            try await followUpGit.snapshot(in: workspace), in: workspace, branchPrefix: "sylvra/a", message: "A")
        // Regression: the session's own commits (and messages) went out; now one commit on the start.
        #expect(try await git.run(["log", "--format=%s", "\(workspace.baseSHA)..\(branch)"], in: origin) == "A")
        #expect(try await git.run(["show", "\(branch):a.txt"], in: origin) == "x")
    }

    /// Regression: the snapshot staged everything in the index the session works with.
    @Test func aSnapshotLeavesTheSessionsIndexAlone() async throws {
        let (root, _, workspace) = try await makeWorkspace()
        defer { try? FileManager.default.removeItem(at: root) }
        try "staged".write(to: workspace.directory.appending(path: "s.txt"), atomically: true, encoding: .utf8)
        try await git.run(["add", "s.txt"], in: workspace.directory)
        try "new".write(to: workspace.directory.appending(path: "n.txt"), atomically: true, encoding: .utf8)
        let before = try await git.run(["status", "--porcelain"], in: workspace.directory)

        let snapshot = try await FollowUpGit(git: git).snapshot(in: workspace)
        #expect(Set(snapshot.files) == ["s.txt", "n.txt"])
        #expect(try await git.run(["status", "--porcelain"], in: workspace.directory) == before)
        let gitDirectory = try await git.run(["rev-parse", "--absolute-git-dir"], in: workspace.directory)
        let left = try FileManager.default.contentsOfDirectory(atPath: gitDirectory)
        #expect(!left.contains { $0.hasPrefix("sylvra-snapshot-") })
    }

    /// Regression: the session kept writing after the confirmation, and that went out with the pull request.
    @Test func onlyTheConfirmedSnapshotIsPushed() async throws {
        let (root, origin, workspace) = try await makeWorkspace()
        defer { try? FileManager.default.removeItem(at: root) }
        let file = workspace.directory.appending(path: "a.txt")
        try "seen".write(to: file, atomically: true, encoding: .utf8)
        let followUpGit = FollowUpGit(git: git)
        let snapshot = try await followUpGit.snapshot(in: workspace)

        try "not seen".write(to: file, atomically: true, encoding: .utf8)
        try "x".write(to: workspace.directory.appending(path: "b.txt"), atomically: true, encoding: .utf8)
        let branch = try await followUpGit.publish(snapshot, in: workspace, branchPrefix: "sylvra/a", message: "A")

        #expect(try await git.run(["show", "\(branch):a.txt"], in: origin) == "seen")
        #expect(try await git.run(["ls-tree", "--name-only", branch], in: origin) == ".lint.yml\na.txt")
        // Building again (after the first pull request was closed) gets a branch of its own.
        try await Task.sleep(for: .seconds(1.1))
        let again = try await followUpGit.publish(snapshot, in: workspace, branchPrefix: "sylvra/a", message: "A")
        #expect(again != branch)
    }

    /// Regression: binary content changes left the fingerprint as it was, and non-ASCII names came back quoted.
    @Test func binaryContentAndNonASCIINamesAreTracked() async throws {
        let (root, _, workspace) = try await makeWorkspace()
        defer { try? FileManager.default.removeItem(at: root) }
        let image = workspace.directory.appending(path: "Übersicht.png")
        try Data([0, 1, 2, 0]).write(to: image)
        let followUpGit = FollowUpGit(git: git)
        #expect(try await followUpGit.changedFiles(in: workspace) == ["Übersicht.png"])
        let first = try await followUpGit.snapshot(in: workspace)
        #expect(first.files == ["Übersicht.png"])

        try Data([0, 9, 9, 0]).write(to: image)
        #expect(try await followUpGit.snapshot(in: workspace) != first)
    }
}
