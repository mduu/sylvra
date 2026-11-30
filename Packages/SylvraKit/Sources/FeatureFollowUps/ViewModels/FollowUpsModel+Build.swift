import Foundation
import SylvraCore

// MARK: - Building a follow-up as its own pull request, issues

extension FollowUpsModel {
    public func buildKey(_ followUp: FollowUp, in id: PullRequestID) -> String {
        "\(id.repositoryName)|\(followUp.id)"
    }

    /// The repository (`owner/name`) a `buildKey` belongs to, so callers never parse the key themselves.
    public func repositoryName(ofBuild key: String) -> String {
        String(key.split(separator: "|", maxSplits: 1).first ?? "")
    }

    public func build(of followUp: FollowUp, in id: PullRequestID) -> FollowUpBuild? {
        builds[buildKey(followUp, in: id)]
    }

    /// Whether the signed-in user may push to the repository (`nil`: not known yet).
    public func canPush(to id: PullRequestID) -> Bool? { repositories[id.repositoryName]?.canPush }

    /// Builds being prepared or published (for the activity indicator), as `buildKey`s. A failed preparation is
    /// not busy: it waits for the user to try again or close it.
    public var busyBuilds: [String] {
        builds.filter { $0.value.isBusy }.map(\.key).sorted()
    }

    /// The worktrees of all builds: the automatic worktree cleanup leaves them alone.
    public var buildDirectories: [URL] {
        builds.values.compactMap { $0.workspace?.directory }
    }

    /// How long what became of the follow-up pull requests counts as current.
    static let outcomesInterval: TimeInterval = 5 * 60

    /// Loads what GitHub says about the repository when it is shown: whether the user may push (once per launch),
    /// and what became of the follow-up pull requests opened earlier (again after `outcomesInterval`, so one
    /// merged or closed while Sylvra runs is noticed).
    public func loadRepository(of id: PullRequestID, now: Date = .now) async {
        let name = id.repositoryName
        if let checked = outcomesCheckedAt[name], now.timeIntervalSince(checked) < Self.outcomesInterval { return }
        outcomesCheckedAt[name] = now
        if repositories[name] == nil {
            do {
                repositories[name] = try await publisher.repositoryInfo(id.repositoryRef)
            } catch {
                outcomesCheckedAt[name] = nil
                return
            }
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
        // A failed preparation can be tried again; one that is still running can't be started twice.
        guard builds[key]?.isBusy != true else { return }
        builds[key] = FollowUpBuild(phase: .preparing, baseBranch: "")
        buildStarts[key] = (mode, external)
        // A discarded attempt may still be finishing (and removing its worktree, which has the same path): the
        // new one starts after it.
        let previous = buildTasks[key]
        previous?.cancel()
        buildTasks[key] = Task { [weak self] in
            await previous?.value
            guard !Task.isCancelled else { return }
            await self?.prepare(followUp, in: id, mode: mode, external: external)
        }
    }

    /// Started the same way as before: *Try Again* after the worktree could not be prepared, or *Show Session*
    /// when the session's terminal tab is gone (a new session in the same worktree).
    public func startAgain(_ followUp: FollowUp, in id: PullRequestID) {
        let start = buildStarts[buildKey(followUp, in: id)] ?? (.build, false)
        startSession(for: followUp, in: id, mode: start.mode, external: start.external)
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
                repository: id.repositoryRef, name: followUp.buildName, baseBranch: info.defaultBranch)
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
                // Switched off in the settings, or Sylvra is in the background: no git runs until that changes.
                guard self.isEnabled(), self.isAppActive() else { continue }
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

    /// Shows the build's changes for review, as one snapshot: the pull request is later proposed with exactly
    /// what was shown here.
    public func reviewChanges(of followUp: FollowUp, in id: PullRequestID) async {
        let key = buildKey(followUp, in: id)
        guard let workspace = builds[key]?.workspace else { return }
        do {
            try await showChanges(try await git.snapshot(in: workspace), of: followUp, in: id, notice: nil)
        } catch {
            builds[key]?.error = error.localizedDescription
        }
    }

    private func showChanges(
        _ snapshot: FollowUpSnapshot, of followUp: FollowUp, in id: PullRequestID, notice: String?
    ) async throws {
        let key = buildKey(followUp, in: id)
        guard let workspace = builds[key]?.workspace else { return }
        let diff = try await git.diff(of: snapshot, in: workspace)
        guard builds[key]?.workspace == workspace else { return }
        builds[key]?.changedFiles = snapshot.files
        builds[key]?.error = nil
        reviewedChanges = FollowUpChanges(
            followUp: followUp, pullRequest: id, snapshot: snapshot, diff: diff, notice: notice)
    }

    /// Stops a build and removes its worktree with whatever the session changed there.
    public func discardBuild(of followUp: FollowUp, in id: PullRequestID) async {
        let key = buildKey(followUp, in: id)
        // The cancelled task stays known, so a build started right away waits until it has finished.
        buildTasks[key]?.cancel()
        let workspace = builds[key]?.workspace
        builds[key] = nil
        save()
        if let workspace { await workspaces.remove(workspace) }
    }

    // MARK: Publishing (always confirmed in a sheet)

    /// Opens the confirmation for the pull request with the changes the user just read in *Review Changes*:
    /// what gets pushed is exactly that (see `openPullRequest`). Without such a review, the review opens first —
    /// a file list alone never leads to a push.
    public func proposePullRequest(for followUp: FollowUp, in id: PullRequestID) async {
        guard let reviewed = reviewedChanges, reviewed.id == followUp.id, reviewed.pullRequest == id else {
            return await reviewChanges(of: followUp, in: id)
        }
        let snapshot = reviewed.snapshot
        reviewedChanges = nil
        publication = FollowUpPublication(
            kind: .pullRequest, followUp: followUp, pullRequest: id,
            draft: FollowUpText.pullRequest(for: followUp, reviewedChange: results[id]?.change ?? id.description),
            snapshot: snapshot)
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
                try await openPullRequest(publication, draft: draft)
            }
            self.publication = nil
            return nil
        } catch {
            Self.log.error("Publishing a follow-up failed: \(String(describing: error), privacy: .public)")
            return error.localizedDescription
        }
    }

    private func openPullRequest(_ publication: FollowUpPublication, draft: FollowUpText.Draft) async throws {
        let (followUp, id) = (publication.followUp, publication.pullRequest)
        let key = buildKey(followUp, in: id)
        guard var build = builds[key], let workspace = build.workspace, build.phase == .inSession else {
            throw FollowUpBuildError.noChanges
        }
        // The session may have gone on after the sheet opened: never push what the user hasn't seen. A file list
        // can't show changed content, so the new changes open for review instead of a second confirmation.
        // Without a snapshot to compare with, nothing is pushed.
        let current = try await git.snapshot(in: workspace)
        guard let shown = publication.snapshot, current == shown else {
            self.publication = nil
            try await showChanges(
                current, of: followUp, in: id,
                notice: String(localized: "The session changed files after these were shown. Nothing was pushed."))
            throw FollowUpBuildError.changedSinceShown
        }
        guard !shown.files.isEmpty else { throw FollowUpBuildError.noChanges }
        buildTasks[key]?.cancel()
        build.phase = .publishing
        build.error = nil
        builds[key] = build
        do {
            // Exactly the confirmed snapshot is committed, whatever the session changes from now on. Pushed
            // already (the pull request failed afterwards): the same branch again, no second one.
            let branch: String
            if let pushed = build.pushed, pushed.tree == shown.tree, pushed.message == draft.title {
                branch = pushed.branch
            } else {
                branch = try await git.publish(
                    shown, in: workspace, branchPrefix: "sylvra/\(followUp.buildName)", message: draft.title)
                build.pushed = FollowUpBuild.PushedBranch(tree: shown.tree, message: draft.title, branch: branch)
            }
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
    case changedSinceShown

    public var errorDescription: String? {
        switch self {
        case .noChanges: String(localized: "The session has not changed any files yet.")
        case .changedSinceShown:
            String(
                localized: """
                    The session changed files after they were shown. Review them again before opening the pull \
                    request.
                    """)
        }
    }
}
