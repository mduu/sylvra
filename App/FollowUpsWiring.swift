import FeatureAIReview
import FeatureActivity
import FeatureFollowUps
import FeatureInbox
import FeatureOpenInIDE
import FeaturePullRequest
import FeatureTerminal
import Foundation
import LocalReview
import Platform
import SwiftUI
import SylvraCore

/// Follow-up worktrees come from the checkout slice: on the default branch, in Sylvra's storage, never the
/// user's working copy.
struct CheckoutFollowUpWorkspaces: FollowUpWorkspacePreparing {
    let checkout: CheckoutService

    func prepare(repository: RepositoryRef, name: String, baseBranch: String) async throws -> FollowUpWorkspace {
        let prepared = try await checkout.prepareFollowUpWorktree(
            owner: repository.owner, repository: repository.name, name: name, baseBranch: baseBranch)
        return FollowUpWorkspace(directory: prepared.worktree, baseSHA: prepared.baseSHA)
    }

    func remove(_ workspace: FollowUpWorkspace) async {
        await checkout.removeFollowUpWorktree(workspace.directory)
    }
}

extension AppEnvironment {
    // swiftlint:disable function_parameter_count
    /// Composition: the follow-ups slice knows what to ask and what to build; the AI review supplies the
    /// evidence and the read-only agent, the checkout slice the worktrees, the terminal the agent sessions.
    static func makeFollowUps(
        agent: any AgentProvider, gitHub: GitHubClient, checkout: CheckoutService?, reviews: AIReviewModel,
        details: PullRequestScreenModel, inbox: InboxScreenModel, terminal: TerminalModel, derivesAtOnce: Bool
    ) -> FollowUpsModel {
        let model: FollowUpsModel
        if let checkout {
            model = FollowUpsModel(
                deriver: FollowUpDeriver(
                    agent: AgentFollowUpAnswering(provider: agent, settings: { await reviews.defaultSettings })),
                publisher: GitHubFollowUpPublisher(client: gitHub),
                workspaces: CheckoutFollowUpWorkspaces(checkout: checkout), cache: JSONCache(), defaults: .standard)
        } else {
            // Demo: canned follow-ups, nothing is built or sent.
            let demo = DemoFollowUpServices()
            model = FollowUpsModel(
                deriver: FollowUpDeriver(agent: DemoFollowUpAgent(), unscanned: DemoFollowUps.inventory),
                publisher: demo, workspaces: demo, git: demo)
        }
        model.evidence = { id in
            guard let result = reviews.results[id] else { return nil }
            let title =
                details.detail.flatMap { $0.summary.id == id ? $0.summary.title : nil }
                ?? inbox.summary(for: id)?.title
            return ReviewEvidence(
                result, change: title.map { "\(id) — \($0)" } ?? id.description,
                findings: reviews.visibleFindings(for: id))
        }
        model.checkout = { id in try await checkout?.prepareWorktree(for: id, purpose: .agent) }
        model.openSession = { request in
            // Demo: the worktree is pretend, so no agent session opens.
            guard checkout != nil else { return }
            Task {
                await ClaudeSessions.open(
                    prompt: request.prompt, title: request.title, external: request.external, terminal: terminal
                ) { request.directory }
            }
        }
        model.selectsFirstWhenDerived = derivesAtOnce
        model.isAppActive = { NSApplication.shared.isActive }
        reviews.onFinished = { id in
            guard FollowUpPreferences.isEnabled() else { return }
            guard derivesAtOnce else { return model.reviewFinished(id) }
            model.derive(id)
            reviews.tab = .followUps
        }
        model.resumeWatching()
        return model
    }
    // swiftlint:enable function_parameter_count
}

extension RootScreen {
    /// The Follow-ups tab of the AI inspector (bridges the follow-ups slice into the AI review's inspector);
    /// `nil` while follow-ups are switched off in the settings.
    var followUpsTab: InspectorExtraTab? {
        guard followUpsEnabled else { return nil }
        let environment = environment
        return InspectorExtraTab(
            count: { environment.followUps.count(for: $0) },
            content: { id in
                AnyView(
                    FollowUpsPanel(
                        model: environment.followUps, pullRequestID: id,
                        hasReview: environment.aiReview.results[id] != nil,
                        externalTerminal: environment.terminal.externalTerminal.name,
                        openLocation: { path, line in Task { await environment.diff.reveal(path, line: line) } },
                        chat: { askAI($0) },
                        showPullRequest: { opened in
                            // A pull request Sylvra just opened is not in the inbox yet.
                            Task {
                                await environment.inbox.refresh()
                                showPullRequest(opened)
                            }
                        },
                        showTerminal: { directory in
                            let terminal = environment.terminal
                            guard
                                let session = terminal.sessions.first(where: {
                                    $0.directory.standardizedFileURL == directory.standardizedFileURL
                                })
                            else { return false }
                            environment.bottomPanel.showsCommands = false
                            terminal.selectedID = session.id
                            terminal.show()
                            return true
                        }))
            })
    }

    /// One line in the AI summary that opens the Follow-ups tab; `nil` while there are none.
    var followUpsSummaryLine: AnyView? {
        guard followUpsEnabled, let count = environment.followUps.count(for: selection?.id), count > 0 else {
            return nil
        }
        return AnyView(
            FollowUpSummaryLineView(count: count) {
                environment.aiReview.tab = .followUps
                isInspectorPresented = true
            })
    }

    /// Deriving follow-ups and preparing or publishing a build, for the activity indicator.
    var followUpJobs: [ActivityJob] {
        let model = environment.followUps
        let deriving = model.derivingPullRequests.map { id in
            ActivityJob(
                id: "follow-ups-\(id)", kind: .aiReview,
                title: String(localized: "Follow-ups · \(id.repository) #\(id.number)"), pullRequest: id)
        }
        let building = model.busyBuilds.map { key in
            ActivityJob(
                id: "follow-up-build-\(key)", kind: .followUpBuild,
                title: String(localized: "Building a follow-up · \(model.repositoryName(ofBuild: key))"))
        }
        return deriving + building
    }

    /// How a follow-up job ended, for the activity list and the notification (`nil`: nothing to say).
    func followUpJobMessage(_ jobID: String) -> String? {
        let model = environment.followUps
        for (id, state) in model.deriveStates where jobID == "follow-ups-\(id)" {
            if case .failed(let message) = state { return message }
            // Cancelled, or nothing to derive: no result to report.
            guard let count = model.lastDerivedCounts[id] else { return nil }
            return String(localized: "Follow-ups for the repository: \(count)")
        }
        for (key, build) in model.builds where jobID == "follow-up-build-\(key)" {
            if let error = build.error { return error }
            if case .opened(let reference) = build.phase {
                return String(localized: "Draft pull request #\(reference.number) opened.")
            }
        }
        return nil
    }
}
