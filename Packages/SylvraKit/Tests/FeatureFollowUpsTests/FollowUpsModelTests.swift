import Foundation
import Platform
import SylvraCore
import Testing

@testable import FeatureFollowUps

@MainActor
struct FollowUpsModelTests {
    let id = PullRequestID(owner: "acme", repository: "billing", number: 1234)
    let agent = FakeAgent()
    let services = FakeServices()

    /// A checkout with (or without) an agent configuration, for the scanner.
    private func checkout(agentConfig: Bool) throws -> URL {
        let root = FileManager.default.temporaryDirectory.appending(path: "sylvra-followups-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: root.appending(path: "scripts"), withIntermediateDirectories: true)
        try "".write(to: root.appending(path: "scripts/lint.sh"), atomically: true, encoding: .utf8)
        if agentConfig { try "# Rules".write(to: root.appending(path: "AGENTS.md"), atomically: true, encoding: .utf8) }
        return root
    }

    func makeModel(
        evidence: ReviewEvidence? = DemoFollowUps.evidence, checkout: URL? = nil, agent: FakeAgent? = nil,
        cache: JSONCache? = nil
    ) -> FollowUpsModel {
        let model = FollowUpsModel(
            deriver: FollowUpDeriver(agent: agent ?? self.agent), publisher: services, workspaces: services,
            git: services, cache: cache, pollInterval: nil)
        model.evidence = { _ in evidence }
        model.checkout = { _ in checkout }
        return model
    }

    private var minorOnly: ReviewEvidence {
        ReviewEvidence(change: "acme/billing#1234", findings: [.init(title: "Naming", severity: "minor")])
    }

    // MARK: Deriving

    @Test func aReviewWithAMajorFindingDerivesFollowUpsWithoutAClick() async throws {
        let root = try checkout(agentConfig: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let model = makeModel(checkout: root)
        #expect(model.count(for: id) == nil)

        model.reviewFinished(id)
        #expect(model.deriveState(for: id) == .deriving && model.derivingPullRequests == [id])
        await model.waitForDeriving(id)

        #expect(model.deriveState(for: id) == .idle)
        #expect(await agent.prompts.count == 1)
        // Gates first; the context follow-up rests on weak evidence plus a major finding, so it stays.
        #expect(model.followUps(for: id).map(\.priority) == [.gate, .proseToGate, .context])
        #expect(model.count(for: id) == 3)
        #expect(model.memory(for: id).seenCount(model.followUps(for: id)[0].id) == 1)
        #expect(model.results[id]?.inventory.agentConfigs == ["AGENTS.md"])
    }

    @Test func aReviewWithoutAnythingSevereAsksNoAgentAndShowsNothingUntilAsked() async throws {
        let root = try checkout(agentConfig: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let model = makeModel(evidence: minorOnly, checkout: root)

        model.reviewFinished(id)
        await model.waitForDeriving(id)
        #expect(await agent.prompts.isEmpty)
        #expect(model.count(for: id) == nil)

        // *Derive follow-ups* runs the pass anyway.
        model.derive(id)
        await model.waitForDeriving(id)
        #expect(await agent.prompts.count == 1)
        #expect(model.count(for: id) != nil)
    }

    @Test func aRepositoryWithoutAgentConfigGetsItsFoundationWithoutAnAgentCall() async throws {
        let root = try checkout(agentConfig: false)
        defer { try? FileManager.default.removeItem(at: root) }
        let model = makeModel(evidence: minorOnly, checkout: root)

        model.reviewFinished(id)
        await model.waitForDeriving(id)
        #expect(await agent.prompts.isEmpty)
        let followUps = model.followUps(for: id)
        #expect(followUps.map(\.priority) == [.foundation])
        #expect(followUps[0].change.contains("`scripts/lint.sh`"))
    }

    @Test func automaticDerivingCanBeSwitchedOffPerRepository() async {
        let suite = "sylvra-followups-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)
        defer { defaults?.removePersistentDomain(forName: suite) }
        let model = FollowUpsModel(
            deriver: FollowUpDeriver(agent: agent), publisher: services, workspaces: services, git: services,
            defaults: defaults, pollInterval: nil)
        model.evidence = { _ in DemoFollowUps.evidence }
        var settings = model.settings(for: "acme/billing")
        #expect(settings.derivesAutomatically && settings.agentConfigs == [.claude, .copilot])
        settings.derivesAutomatically = false
        settings.agentConfigs.insert(.cursor)
        model.setSettings(settings, for: "acme/billing")

        model.reviewFinished(id)
        await model.waitForDeriving(id)
        #expect(await agent.prompts.isEmpty && model.deriveState(for: id) == .idle)
        // Other repositories keep the default; the setting survives a restart.
        #expect(model.settings(for: "acme/catalog").derivesAutomatically)
        let again = FollowUpsModel(
            deriver: FollowUpDeriver(agent: agent), publisher: services, workspaces: services, git: services,
            defaults: defaults, pollInterval: nil)
        #expect(again.settings(for: "acme/billing") == settings)
    }

    @Test func aFailingAgentShowsItsMessageAndNoReviewMeansNothingToDerive() async {
        let failing = makeModel(agent: FakeAgent(failure: "Claude Code is not signed in."))
        failing.derive(id)
        await failing.waitForDeriving(id)
        #expect(failing.deriveState(for: id) == .failed("Claude Code is not signed in."))

        let empty = makeModel(evidence: nil)
        empty.derive(id)
        #expect(empty.deriveState(for: id) == .idle)
    }

    @Test func cancellingStopsTheDerivation() async {
        let model = makeModel()
        model.derive(id)
        model.cancelDeriving(id)
        #expect(model.deriveState(for: id) == .idle)
        await Task.yield()
        #expect(model.count(for: id) == nil)
    }

    // MARK: Memory

    @Test func dismissedFollowUpsDisappearAreRememberedAndCanBeRestored() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: "sylvra-cache-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: directory) }
        let cache = JSONCache(directory: directory)
        let model = makeModel(cache: cache)
        model.derive(id)
        await model.waitForDeriving(id)
        let first = try #require(model.followUps(for: id).first)
        model.selectedID = first.id

        model.dismiss(first, in: id)
        #expect(!model.followUps(for: id).contains(first) && model.selectedID == nil)
        #expect(model.dismissed(for: id).map(\.title) == [first.title])

        // A later review of another pull request doesn't bring it back, and the agent is told so.
        await JSONCache.waitForWrites()
        let restarted = makeModel(cache: cache)
        let other = PullRequestID(owner: "acme", repository: "billing", number: 1300)
        restarted.derive(other)
        await restarted.waitForDeriving(other)
        #expect(!restarted.followUps(for: other).contains { $0.id == first.id })
        #expect(await agent.prompts.last?.contains("dismissed by the user: do not suggest again") == true)
        // What it suggested again counts as seen in two changes now.
        let second = try #require(restarted.followUps(for: other).first)
        #expect(restarted.memory(for: other)[second.id]?.seenIn == ["acme/billing#1234", "acme/billing#1300"])

        restarted.restore(first.id, in: id)
        #expect(restarted.dismissed(for: id).isEmpty)
        #expect(restarted.followUps(for: id).contains { $0.id == first.id })
    }

    // MARK: Building

    func derived() async throws -> (FollowUpsModel, FollowUp) {
        let model = makeModel()
        model.derive(id)
        await model.waitForDeriving(id)
        return (model, try #require(model.followUps(for: id).first))
    }

    @Test func buildingGoesFromWorktreeOverTheSessionToADraftPullRequestOnClicksOnly() async throws {
        let (model, followUp) = try await derived()
        var sessions: [FollowUpsModel.SessionRequest] = []
        model.openSession = { sessions.append($0) }
        await model.loadRepository(of: id)
        #expect(model.canPush(to: id) == true)

        // Click 1: Build PR.
        model.startSession(for: followUp, in: id, mode: .build)
        #expect(model.build(of: followUp, in: id)?.phase == .preparing)
        #expect(model.busyBuilds == [model.buildKey(followUp, in: id)])
        await model.buildTasks[model.buildKey(followUp, in: id)]?.value
        // The worktree is on the repository's default branch, and the session starts in it.
        #expect(await services.prepared == ["acme/billing/\(followUp.buildName)@trunk"])
        #expect(model.build(of: followUp, in: id)?.phase == .inSession)
        #expect(sessions.count == 1 && sessions[0].directory.lastPathComponent == followUp.buildName)
        #expect(sessions[0].prompt.contains("Make this change now.") && !sessions[0].external)
        // Nothing was pushed or opened.
        #expect(await services.published.isEmpty)
        #expect(await services.pullRequests.isEmpty)

        // No changes yet: no pull request.
        await propose(followUp, in: model)
        let publication = try #require(model.publication)
        #expect(await model.publish(publication) == "The session has not changed any files yet.")
        #expect(model.build(of: followUp, in: id)?.phase == .inSession)

        // The session changed a file: the card offers the review.
        await services.set(changed: [".github/workflows/pr.yml"])
        await model.refreshChanges(model.buildKey(followUp, in: id))
        #expect(model.build(of: followUp, in: id)?.step == 2)
        await model.reviewChanges(of: followUp, in: id)
        #expect(model.reviewedChanges?.diff == DemoFollowUps.diff)
        #expect(model.reviewedChanges?.files == [".github/workflows/pr.yml"])

        // Click 2 and 3: Open Pull Request… and the confirmation, with an edited title.
        await propose(followUp, in: model)
        #expect(model.reviewedChanges == nil)
        var edited = try #require(model.publication)
        // The sheet lists exactly what will be committed.
        #expect(edited.files == [".github/workflows/pr.yml"])
        #expect(edited.draft.body.contains("Follow-up from the AI review of acme/billing#1234 — Add invoice export"))
        edited.draft.title = "  Run tests in CI  "
        #expect(await model.publish(edited) == nil)

        let branch = "sylvra/\(followUp.buildName)-c0ffee1"
        #expect(await services.published == ["\(branch): Run tests in CI [.github/workflows/pr.yml]"])
        #expect(await services.pullRequests == ["acme/billing \(branch) → trunk: Run tests in CI"])
        #expect(model.publication == nil)
        guard case .opened(let reference) = model.build(of: followUp, in: id)?.phase else {
            Issue.record("the build is not finished")
            return
        }
        #expect(reference.number == 77)
        #expect(model.memory(for: id)[followUp.id]?.state == .pullRequest)
        #expect(model.memory(for: id)[followUp.id]?.number == 77)
        // The worktree is gone once the pull request exists.
        #expect(await services.removed.count == 1)
    }

    @Test func aFailedPushKeepsTheSessionAndItsWorktree() async throws {
        let (model, followUp) = try await derived()
        model.startSession(for: followUp, in: id, mode: .build)
        await model.buildTasks[model.buildKey(followUp, in: id)]?.value
        await services.set(changed: ["a"], pushFails: true)
        await propose(followUp, in: model)
        let error = await model.publish(try #require(model.publication))
        #expect(error != nil)
        #expect(model.publication != nil)
        #expect(model.build(of: followUp, in: id)?.phase == .inSession)
        #expect(await services.removed.isEmpty)
        #expect(await services.pullRequests.isEmpty)
        #expect(model.memory(for: id).state(of: followUp.id) == .proposed)
    }

    @Test func anOpenSessionIsReusedAndDiscardingRemovesTheWorktree() async throws {
        let (model, followUp) = try await derived()
        var sessions: [FollowUpsModel.SessionRequest] = []
        model.openSession = { sessions.append($0) }
        model.startSession(for: followUp, in: id, mode: .explore, external: true)
        await model.buildTasks[model.buildKey(followUp, in: id)]?.value
        #expect(sessions.last?.external == true)
        #expect(sessions.last?.prompt.contains("Do not change anything yet.") == true)

        model.startSession(for: followUp, in: id, mode: .build)
        #expect(sessions.count == 2 && sessions[0].directory == sessions[1].directory)
        #expect(await services.prepared.count == 1)

        await model.discardBuild(of: followUp, in: id)
        #expect(model.build(of: followUp, in: id) == nil)
        #expect(await services.removed == [sessions[0].directory])
    }

    @Test func issuesAreCreatedOnlyThroughTheConfirmationAndRemembered() async throws {
        let (model, followUp) = try await derived()
        await services.set(canPush: false)
        await model.loadRepository(of: id)
        #expect(model.canPush(to: id) == false)

        model.proposeIssue(for: followUp, in: id)
        #expect(await services.issues.isEmpty)
        var publication = try #require(model.publication)
        #expect(publication.kind == .issue)
        publication.draft.title = " "
        #expect(await model.publish(publication) == "The title is empty.")
        publication.draft.title = "Run the tests in CI"
        #expect(await model.publish(publication) == nil)
        #expect(await services.issues.map(\.title) == ["Run the tests in CI"])
        #expect(model.memory(for: id)[followUp.id]?.state == .issue)
        #expect(model.memory(for: id)[followUp.id]?.number == 78)
    }

    @Test func mergedFollowUpPullRequestsAreNoticedWhenTheRepositoryLoads() async throws {
        let (model, followUp) = try await derived()
        model.update(id.repositoryName) { $0.setState(.pullRequest, for: followUp, number: 77) }
        let start = Date.now
        await model.loadRepository(of: id, now: start)
        #expect(model.memory(for: id).state(of: followUp.id) == .pullRequest)

        // Regression: merged while Sylvra ran, it stayed "open" until the next launch.
        await services.set(outcomes: [77: true])
        await model.loadRepository(of: id, now: start.addingTimeInterval(60))
        #expect(model.memory(for: id).state(of: followUp.id) == .pullRequest)
        await model.loadRepository(of: id, now: start.addingTimeInterval(FollowUpsModel.outcomesInterval + 1))
        #expect(model.memory(for: id).state(of: followUp.id) == .merged)
        #expect(!model.followUps(for: id).isEmpty)
    }
}
