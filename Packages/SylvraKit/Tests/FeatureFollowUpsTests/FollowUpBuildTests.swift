import Foundation
import Platform
import SylvraCore
import Testing

@testable import FeatureFollowUps

/// Building a follow-up: failures, what is pushed, names.
extension FollowUpsModelTests {
    /// *Open Pull Request…* as the review sheet offers it: after *Review Changes*.
    func propose(_ followUp: FollowUp, in model: FollowUpsModel) async {
        if model.reviewedChanges == nil { await model.reviewChanges(of: followUp, in: id) }
        await model.proposePullRequest(for: followUp, in: id)
    }

    /// Regression: proposed from the card, the sheet showed only file names and pushed content never read.
    @Test func aPullRequestIsOnlyProposedAfterReadingTheDiff() async throws {
        let (model, followUp) = try await derived()
        model.startSession(for: followUp, in: id, mode: .build)
        await model.buildTasks[model.buildKey(followUp, in: id)]?.value
        await services.set(changed: ["a.yml"])
        await model.proposePullRequest(for: followUp, in: id)
        #expect(model.publication == nil)
        #expect(model.reviewedChanges?.files == ["a.yml"])
    }

    @Test func whatTheReviewCantShowIsNamed() {
        #expect(FollowUpChangesView.unseenWarning(for: DemoFollowUps.diff) == nil)
        let long = Array(repeating: "+x", count: FollowUpDiffView.lineLimit + 1).joined(separator: "\n")
        #expect(FollowUpChangesView.unseenWarning(for: long)?.contains("contains all of it") == true)
        #expect(FollowUpChangesView.unseenWarning(for: "Binary files a/x.png and b/x.png differ") != nil)
    }

    /// A new title after a failed pull request is a new commit: the commit message is never a stale title.
    @Test func aNewTitleAfterAFailedPullRequestIsANewCommit() async throws {
        let (model, followUp) = try await derived()
        model.startSession(for: followUp, in: id, mode: .build)
        await model.buildTasks[model.buildKey(followUp, in: id)]?.value
        await services.set(changed: ["a.yml"], pullRequestFails: true)
        await propose(followUp, in: model)
        var shown = try #require(model.publication)
        #expect(await model.publish(shown) != nil)

        await services.set(pullRequestFails: false)
        shown.draft.title = "Better title"
        #expect(await model.publish(shown) == nil)
        #expect(await services.published.count == 2)
        #expect(await services.published.last?.contains("Better title") == true)
    }

    /// Regression: a failed preparation stayed "busy" in the activity indicator and a new click did nothing.
    @Test func aFailedPreparationIsNotBusyAndCanBeTriedAgain() async throws {
        let (model, followUp) = try await derived()
        let key = model.buildKey(followUp, in: id)
        await services.set(prepareFails: true)
        model.startSession(for: followUp, in: id, mode: .build)
        await model.buildTasks[key]?.value
        #expect(model.build(of: followUp, in: id)?.error != nil)
        #expect(model.busyBuilds.isEmpty)

        await services.set(prepareFails: false)
        model.startSession(for: followUp, in: id, mode: .build)
        #expect(model.busyBuilds == [key])
        await model.buildTasks[key]?.value
        #expect(model.build(of: followUp, in: id)?.phase == .inSession)
    }

    /// Regression: what the session changed after the sheet opened was pushed without the user seeing it.
    @Test func refusesToPushChangesMadeAfterTheSheetOpened() async throws {
        let (model, followUp) = try await derived()
        model.startSession(for: followUp, in: id, mode: .build)
        await model.buildTasks[model.buildKey(followUp, in: id)]?.value
        await services.set(changed: ["a.yml"])
        await propose(followUp, in: model)
        let shown = try #require(model.publication)

        await services.set(changed: ["a.yml", ".env"], diff: DemoFollowUps.diff + "+SECRET=1\n")
        #expect(await model.publish(shown) == FollowUpBuildError.changedSinceShown.errorDescription)
        #expect(await services.published.isEmpty)
        // No second confirmation of a mere file list: the new changes open for review, with a note.
        #expect(model.publication == nil)
        #expect(model.reviewedChanges?.files == ["a.yml", ".env"])
        #expect(model.reviewedChanges?.diff.contains("+SECRET=1") == true)
        #expect(model.reviewedChanges?.notice != nil)
        // The same sheet confirmed again still pushes nothing.
        #expect(await model.publish(shown) != nil)
        #expect(await services.published.isEmpty)
        // Proposed from the review: now it goes out.
        await propose(followUp, in: model)
        #expect(await model.publish(try #require(model.publication)) == nil)
        #expect(await services.published.count == 1)
    }

    /// Regression: when the content couldn't be read before the push, the check was skipped and it pushed anyway.
    @Test func pushesNothingWhenTheChangesCantBeRead() async throws {
        let (model, followUp) = try await derived()
        model.startSession(for: followUp, in: id, mode: .build)
        await model.buildTasks[model.buildKey(followUp, in: id)]?.value
        await services.set(changed: ["a.yml"])
        await propose(followUp, in: model)
        let shown = try #require(model.publication)

        await services.set(snapshotFails: true)
        #expect(await model.publish(shown) != nil)
        #expect(await services.published.isEmpty)
        #expect(model.build(of: followUp, in: id)?.phase == .inSession)
    }

    /// Regression: the sheet compared with the worktree when it opened, not with what *Review Changes* showed.
    @Test func thePullRequestIsWhatReviewChangesShowed() async throws {
        let (model, followUp) = try await derived()
        model.startSession(for: followUp, in: id, mode: .build)
        await model.buildTasks[model.buildKey(followUp, in: id)]?.value
        await services.set(changed: ["a.yml"])
        await model.reviewChanges(of: followUp, in: id)
        // Same file, new content, while the user read the diff.
        await services.set(diff: DemoFollowUps.diff + "+more\n")
        await propose(followUp, in: model)
        let shown = try #require(model.publication)

        #expect(await model.publish(shown) == FollowUpBuildError.changedSinceShown.errorDescription)
        #expect(await services.published.isEmpty)
    }

    /// Regression: a discarded preparation that finished late removed the worktree of the next attempt.
    @Test func aNewAttemptWaitsForTheDiscardedOne() async throws {
        let (model, followUp) = try await derived()
        let key = model.buildKey(followUp, in: id)
        await services.set(slowFirstPrepare: true)
        model.startSession(for: followUp, in: id, mode: .build)
        try await Task.sleep(for: .milliseconds(20))
        await model.discardBuild(of: followUp, in: id)
        model.startSession(for: followUp, in: id, mode: .build)
        await model.buildTasks[key]?.value
        #expect(model.build(of: followUp, in: id)?.phase == .inSession)
        let name = followUp.buildName
        // The first attempt removed its worktree before the second prepared it again.
        #expect(await services.events == ["prepare \(name)", "remove \(name)", "prepare \(name)"])
    }

    /// Regression: when the pull request failed after the push, every new attempt left another branch behind.
    @Test func aPushedBranchIsUsedAgainWhenThePullRequestFailed() async throws {
        let (model, followUp) = try await derived()
        model.startSession(for: followUp, in: id, mode: .build)
        await model.buildTasks[model.buildKey(followUp, in: id)]?.value
        await services.set(changed: ["a.yml"], pullRequestFails: true)
        await propose(followUp, in: model)
        let shown = try #require(model.publication)
        #expect(await model.publish(shown) != nil)

        await services.set(pullRequestFails: false)
        #expect(await model.publish(shown) == nil)
        #expect(await services.published.count == 1)
        #expect(await services.pullRequests.count == 1)
    }

    @Test func tryAgainStartsTheSameWayAsBefore() async throws {
        let (model, followUp) = try await derived()
        var sessions: [FollowUpsModel.SessionRequest] = []
        model.openSession = { sessions.append($0) }
        await services.set(prepareFails: true)
        model.startSession(for: followUp, in: id, mode: .explore, external: true)
        await model.buildTasks[model.buildKey(followUp, in: id)]?.value
        await services.set(prepareFails: false)
        model.startAgain(followUp, in: id)
        await model.buildTasks[model.buildKey(followUp, in: id)]?.value
        #expect(sessions.count == 1 && sessions[0].external)
    }

    @Test func similarTitlesGetTheirOwnWorktreeAndBranch() {
        func followUp(_ id: String, _ title: String) -> FollowUp {
            FollowUp(id: id, priority: .gate, title: title, rationale: "", change: "")
        }
        let export = followUp("gate:export", "Add a round-trip test for every export format")
        let imports = followUp("gate:import", "Add a round-trip test for every import format")
        #expect(export.slug == imports.slug)
        #expect(export.buildName != imports.buildName)
        // Stable: the same follow-up finds its worktree again after a relaunch.
        #expect(export.buildName == followUp("gate:export", export.title).buildName)
    }
}
