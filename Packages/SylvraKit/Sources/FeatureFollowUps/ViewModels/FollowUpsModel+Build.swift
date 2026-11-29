import Foundation
import SylvraCore

// MARK: - Building a follow-up as its own pull request, issues

extension FollowUpsModel {
    public func buildKey(_ followUp: FollowUp, in id: PullRequestID) -> String {
        "\(id.repositoryName)|\(followUp.id)"
    }

    public func build(of followUp: FollowUp, in id: PullRequestID) -> FollowUpBuild? {
        builds[buildKey(followUp, in: id)]
    }

    /// Whether the signed-in user may push to the repository (`nil`: not known yet).
    public func canPush(to id: PullRequestID) -> Bool? { repositories[id.repositoryName]?.canPush }

    /// Builds being prepared or published (for the activity indicator), as `buildKey`s.
    public var busyBuilds: [String] {
        builds.filter { $0.value.phase == .preparing || $0.value.phase == .publishing }.map(\.key).sorted()
    }

    /// Loads what GitHub says about the repository (once per launch): whether the user may push, and what
    /// became of the follow-up pull requests opened earlier.
    public func loadRepository(of id: PullRequestID) async {
        let name = id.repositoryName
        guard loadedRepositories.insert(name).inserted else { return }
        do {
            repositories[name] = try await publisher.repositoryInfo(id.repositoryRef)
        } catch {
            loadedRepositories.remove(name)
            return
        }
        for (followUpID, record) in memory(for: id).records where record.state == .pullRequest {
            guard let number = record.number,
                let merged = try? await publisher.pullRequestOutcome(number, in: id.repositoryRef)
            else { continue }
            update(name) { $0.resolvePullRequest(of: followUpID, merged: merged) }
        }
    }

    /// *Build PR* and *Open AI session*: a worktree of its own on the default branch, then an interactive agent
    /// session in it. Started by a click; a session that is already open is shown again.
    public func startSession(
        for followUp: FollowUp, in id: PullRequestID, mode: FollowUpText.SessionMode, external: Bool = false
    ) {
        let key = buildKey(followUp, in: id)
        if let build = builds[key], build.phase == .inSession, let workspace = build.workspace {
            open(followUp, in: id, workspace: workspace, mode: mode, external: external)
            return
        }
        guard builds[key]?.phase != .preparing, builds[key]?.phase != .publishing else { return }
        builds[key] = FollowUpBuild(phase: .preparing, baseBranch: "")
        buildTasks[key]?.cancel()
        buildTasks[key] = Task { [weak self] in
            await self?.prepare(followUp, in: id, mode: mode, external: external)
        }
    }

    private func prepare(
        _ followUp: FollowUp, in id: PullRequestID, mode: FollowUpText.SessionMode, external: Bool
    ) async {
        let key = buildKey(followUp, in: id)
        do {
            let info: FollowUpRepositoryInfo
            if let known = repositories[id.repositoryName] {
                info = known
            } else {
                info = try await publisher.repositoryInfo(id.repositoryRef)
                repositories[id.repositoryName] = info
            }
            let workspace = try await workspaces.prepare(
                repository: id.repositoryRef, name: followUp.slug, baseBranch: info.defaultBranch)
            guard !Task.isCancelled else {
                await workspaces.remove(workspace)
                return
            }
            builds[key] = FollowUpBuild(phase: .inSession, workspace: workspace, baseBranch: info.defaultBranch)
            save()
            open(followUp, in: id, workspace: workspace, mode: mode, external: external)
            watch(key)
        } catch {
            guard !Task.isCancelled else { return }
            Self.log.error("Preparing a follow-up worktree failed: \(String(describing: error), privacy: .public)")
            var failed = FollowUpBuild(phase: .preparing, baseBranch: "")
            failed.error = error.localizedDescription
            builds[key] = failed
        }
    }

    private func open(
        _ followUp: FollowUp, in id: PullRequestID, workspace: FollowUpWorkspace, mode: FollowUpText.SessionMode,
        external: Bool
    ) {
        openSession(
            SessionRequest(
                prompt: FollowUpText.sessionPrompt(for: followUp, repository: id.repositoryName, mode: mode),
                directory: workspace.directory, title: "Follow-up · \(id.repository)", external: external))
    }

    /// Looks for changed files while the session is open, so the card can offer the review.
    func watch(_ key: String) {
        guard let pollInterval else { return }
        buildTasks[key] = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: pollInterval)
                guard !Task.isCancelled, let self, self.builds[key]?.phase == .inSession else { return }
                await self.refreshChanges(key)
            }
        }
    }

    /// Watches the sessions that were open when Sylvra quit.
    public func resumeWatching() {
        for (key, build) in builds where build.phase == .inSession && buildTasks[key] == nil { watch(key) }
    }

    public func refreshChanges(_ key: String) async {
        guard let build = builds[key], build.phase == .inSession, let workspace = build.workspace else { return }
        guard let files = try? await git.changedFiles(in: workspace), builds[key]?.phase == .inSession else { return }
        if builds[key]?.changedFiles != files { builds[key]?.changedFiles = files }
    }

    /// Shows the build's changes for review.
    public func reviewChanges(of followUp: FollowUp, in id: PullRequestID) async {
        let key = buildKey(followUp, in: id)
        await refreshChanges(key)
        guard let build = builds[key], let workspace = build.workspace else { return }
        do {
            let diff = try await git.diff(in: workspace)
            reviewedChanges = FollowUpChanges(
                followUp: followUp, pullRequest: id, files: build.changedFiles, diff: diff)
        } catch {
            builds[key]?.error = error.localizedDescription
        }
    }

    /// Stops a build and removes its worktree with whatever the session changed there.
    public func discardBuild(of followUp: FollowUp, in id: PullRequestID) async {
        let key = buildKey(followUp, in: id)
        buildTasks[key]?.cancel()
        buildTasks[key] = nil
        let workspace = builds[key]?.workspace
        builds[key] = nil
        save()
        if let workspace { await workspaces.remove(workspace) }
    }

    // MARK: Publishing (always confirmed in a sheet)

    public func proposePullRequest(for followUp: FollowUp, in id: PullRequestID) {
        reviewedChanges = nil
        publication = FollowUpPublication(
            kind: .pullRequest, followUp: followUp, pullRequest: id,
            draft: FollowUpText.pullRequest(for: followUp, reviewedChange: results[id]?.change ?? id.description))
    }

    public func proposeIssue(for followUp: FollowUp, in id: PullRequestID) {
        publication = FollowUpPublication(
            kind: .issue, followUp: followUp, pullRequest: id,
            draft: FollowUpText.issue(for: followUp, reviewedChange: results[id]?.change ?? id.description))
    }

    /// The user confirmed the sheet: creates the issue, or pushes the build's branch and opens the draft pull
    /// request. Returns what went wrong, for the sheet to show (`nil`: done, the sheet closes).
    @discardableResult
    public func publish(_ publication: FollowUpPublication) async -> String? {
        let draft = FollowUpText.Draft(
            title: publication.draft.title.trimmingCharacters(in: .whitespacesAndNewlines),
            body: publication.draft.body)
        guard !draft.title.isEmpty else { return String(localized: "The title is empty.") }
        let (followUp, id) = (publication.followUp, publication.pullRequest)
        do {
            switch publication.kind {
            case .issue:
                let issue = try await publisher.createIssue(in: id.repositoryRef, draft: draft)
                update(id.repositoryName) { $0.setState(.issue, for: followUp, number: issue.number, url: issue.url) }
            case .pullRequest:
                try await openPullRequest(for: followUp, in: id, draft: draft)
            }
            self.publication = nil
            return nil
        } catch {
            Self.log.error("Publishing a follow-up failed: \(String(describing: error), privacy: .public)")
            return error.localizedDescription
        }
    }

    private func openPullRequest(for followUp: FollowUp, in id: PullRequestID, draft: FollowUpText.Draft) async throws {
        let key = buildKey(followUp, in: id)
        guard var build = builds[key], let workspace = build.workspace, build.phase == .inSession else {
            throw FollowUpBuildError.noChanges
        }
        guard try await !git.changedFiles(in: workspace).isEmpty else { throw FollowUpBuildError.noChanges }
        buildTasks[key]?.cancel()
        build.phase = .publishing
        build.error = nil
        builds[key] = build
        do {
            let branch = "sylvra/\(followUp.slug)-\(workspace.baseSHA.prefix(7))"
            try await git.publish(workspace, branch: branch, message: draft.title)
            let reference = try await publisher.openDraftPullRequest(
                in: id.repositoryRef, draft: draft, head: branch, base: build.baseBranch)
            build.phase = .opened(reference)
            build.workspace = nil
            builds[key] = build
            update(id.repositoryName) {
                $0.setState(.pullRequest, for: followUp, number: reference.number, url: reference.url)
            }
            await workspaces.remove(workspace)
        } catch {
            // The worktree and the session stay: the user can try again or copy the changes out.
            build.phase = .inSession
            builds[key] = build
            watch(key)
            throw error
        }
    }
}

public enum FollowUpBuildError: Error, LocalizedError, Equatable {
    case noChanges

    public var errorDescription: String? {
        switch self {
        case .noChanges: String(localized: "The session has not changed any files yet.")
        }
    }
}
