import Foundation
import Platform
import SylvraCore
import Testing

@testable import FeatureFollowUps

/// Building a follow-up: failures, what is pushed, names.
extension FollowUpsModelTests {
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
        await model.proposePullRequest(for: followUp, in: id)
        let shown = try #require(model.publication)

        await services.set(changed: ["a.yml", ".env"], diff: DemoFollowUps.diff + "+SECRET=1\n")
        #expect(await model.publish(shown) == FollowUpBuildError.changedSinceShown.errorDescription)
        #expect(await services.published.isEmpty)
        #expect(model.publication?.files == ["a.yml", ".env"])
        // Confirmed again with the updated list: now it goes out.
        #expect(await model.publish(shown) == nil)
        #expect(await services.published.count == 1)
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
