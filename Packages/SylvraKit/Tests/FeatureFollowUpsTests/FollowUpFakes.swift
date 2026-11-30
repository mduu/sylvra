import Foundation
import Platform
import SylvraCore
import Testing

@testable import FeatureFollowUps

/// Answers the root-cause pass with canned JSON and counts the calls.
actor FakeAgent: FollowUpAnswering {
    private(set) var prompts: [String] = []
    private let failure: String?

    init(failure: String? = nil) {
        self.failure = failure
    }

    func answer(prompt: String, schema: String, directory: URL?) async throws -> Data {
        prompts.append(prompt)
        if let failure { throw Failure(message: failure) }
        return try await DemoFollowUpAgent(delay: .zero).answer(prompt: prompt, schema: schema, directory: directory)
    }

    struct Failure: LocalizedError {
        let message: String
        var errorDescription: String? { message }
    }
}

/// GitHub, worktrees and git as fakes that record what was asked of them.
actor FakeServices: FollowUpPublishing, FollowUpWorkspacePreparing, FollowUpGitRunning {
    var canPush = true
    var changed: [String] = []
    var pushFails = false
    var outcomes: [Int: Bool] = [:]
    var prepareFails = false
    var diffText = DemoFollowUps.diff
    var snapshotFails = false
    var pullRequestFails = false
    /// The first preparation takes a while and doesn't stop when cancelled (like a `git worktree add` under way).
    var slowFirstPrepare = false
    /// Preparations and removals in the order they finished.
    private(set) var events: [String] = []
    private(set) var prepared: [String] = []
    private(set) var removed: [URL] = []
    private(set) var published: [String] = []
    private(set) var pullRequests: [String] = []
    private(set) var issues: [FollowUpText.Draft] = []

    func set(
        canPush: Bool? = nil, changed: [String]? = nil, pushFails: Bool? = nil, outcomes: [Int: Bool]? = nil,
        prepareFails: Bool? = nil, diff: String? = nil, snapshotFails: Bool? = nil, slowFirstPrepare: Bool? = nil,
        pullRequestFails: Bool? = nil
    ) {
        if let pullRequestFails { self.pullRequestFails = pullRequestFails }
        if let slowFirstPrepare { self.slowFirstPrepare = slowFirstPrepare }
        if let snapshotFails { self.snapshotFails = snapshotFails }
        if let prepareFails { self.prepareFails = prepareFails }
        if let diff { diffText = diff }
        if let canPush { self.canPush = canPush }
        if let changed { self.changed = changed }
        if let pushFails { self.pushFails = pushFails }
        if let outcomes { self.outcomes = outcomes }
    }

    func repositoryInfo(_ repository: RepositoryRef) async throws -> FollowUpRepositoryInfo {
        FollowUpRepositoryInfo(defaultBranch: "trunk", canPush: canPush)
    }

    func openDraftPullRequest(
        in repository: RepositoryRef, draft: FollowUpText.Draft, head: String, base: String
    ) async throws -> FollowUpReference {
        if pullRequestFails { throw GitError.failed(command: "POST /pulls", message: "validation failed") }
        pullRequests.append("\(repository.fullName) \(head) → \(base): \(draft.title)")
        return FollowUpReference(number: 77, url: URL(string: "https://github.com/acme/billing/pull/77"))
    }

    func createIssue(in repository: RepositoryRef, draft: FollowUpText.Draft) async throws -> FollowUpReference {
        issues.append(draft)
        return FollowUpReference(number: 78, url: nil)
    }

    func pullRequestOutcome(_ number: Int, in repository: RepositoryRef) async throws -> Bool? { outcomes[number] }

    func prepare(repository: RepositoryRef, name: String, baseBranch: String) async throws -> FollowUpWorkspace {
        if prepareFails { throw GitError.failed(command: "git fetch", message: "offline") }
        if slowFirstPrepare, prepared.isEmpty {
            await Task.detached { try? await Task.sleep(for: .milliseconds(100)) }.value
        }
        prepared.append("\(repository.fullName)/\(name)@\(baseBranch)")
        events.append("prepare \(name)")
        return FollowUpWorkspace(directory: URL(fileURLWithPath: "/tmp/follow-ups/\(name)"), baseSHA: "abc1234def")
    }

    func remove(_ workspace: FollowUpWorkspace) async {
        removed.append(workspace.directory)
        events.append("remove \(workspace.directory.lastPathComponent)")
    }

    func changedFiles(in workspace: FollowUpWorkspace) async throws -> [String] { changed }

    /// The "tree" stands for the content: it changes with the files and the diff.
    func snapshot(in workspace: FollowUpWorkspace) async throws -> FollowUpSnapshot {
        if snapshotFails { throw GitError.failed(command: "git write-tree", message: "index.lock exists") }
        return FollowUpSnapshot(tree: changed.joined(separator: ",") + "|" + diffText, files: changed)
    }

    func diff(of snapshot: FollowUpSnapshot, in workspace: FollowUpWorkspace) async throws -> String { diffText }

    func publish(
        _ snapshot: FollowUpSnapshot, in workspace: FollowUpWorkspace, branchPrefix: String, message: String
    ) async throws -> String {
        if pushFails { throw GitError.failed(command: "git push", message: "rejected") }
        let branch = "\(branchPrefix)-c0ffee1"
        published.append("\(branch): \(message) [\(snapshot.files.joined(separator: ", "))]")
        return branch
    }
}
