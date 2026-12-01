import Foundation
import SylvraCore
import Testing

@testable import FeatureAIReview

/// The findings as a to-do list: done or dismissed ones leave it, can be reopened and stay so after a restart.
@MainActor
struct FindingToDoTests {
    private let id = PullRequestID(owner: "acme", repository: "billing", number: 1234)

    private func reviewed() async -> (AIReviewModel, UserDefaults) {
        let defaults = UserDefaults(suiteName: "sylvra-todo-\(UUID().uuidString)") ?? .standard
        let model = AIReviewModel(
            engine: ReviewEngine(provider: DemoAgentProvider(delay: .zero)),
            files: { _ in
                [
                    ReviewableFile(
                        path: "Sources/Billing/InvoiceService.swift", patch: "@@ -1 +1 @@\n+x",
                        changedNewLines: Set(8...10), visibleNewLines: Set(5...13), isNoise: false)
                ]
            },
            workspace: { _ in nil }, defaults: defaults)
        await model.run(id, title: "Add invoice export", body: "")
        return (model, defaults)
    }

    @Test func doneFindingsStaySmallDismissedOnesLeaveAndBothCanBeReopened() async throws {
        let (model, _) = await reviewed()
        let findings = model.visibleFindings(for: id)
        try #require(findings.count >= 2)
        model.selectedFindingID = findings[0].id
        model.markDone(findings[0])
        model.dismiss(findings[1])
        // The done card folds up; the done finding stays in the list and the diff, the dismissed one goes.
        #expect(model.selectedFindingID == nil)
        #expect(model.visibleFindings(for: id).count == findings.count - 2)
        #expect(model.listedFindings(for: id).contains(findings[0]) && model.isDone(findings[0]))
        #expect(!model.listedFindings(for: id).contains(findings[1]))
        #expect(model.dismissedFindings(for: id) == [findings[1]])
        #expect(model.findingProgress(for: id) == (2, findings.count))
        let inDiff = model.findings(for: id).map(\.id)
        #expect(inDiff.contains(findings[0].id) == findings[0].isAnchored && !inDiff.contains(findings[1].id))

        model.reopen(findings[1])
        model.reopen(findings[0])
        #expect(model.visibleFindings(for: id) == findings)
        #expect(model.findingProgress(for: id).settled == 0)
    }

    /// *Turn into comment*: the finding is checked off once its comment is on GitHub.
    @Test func aPostedCommentChecksItsFindingOff() async throws {
        let (model, _) = await reviewed()
        let first = try #require(model.visibleFindings(for: id).first)
        model.markDone(findingID: UUID())
        #expect(model.findingStatuses.isEmpty)
        model.markDone(findingID: first.id)
        #expect(model.isDone(first))
    }

    @Test func statusesSurviveARestartWhileTheirFindingsExist() async throws {
        let (model, defaults) = await reviewed()
        let first = try #require(model.visibleFindings(for: id).first)
        model.markDone(first)
        let loaded = AIReviewModel.loadFindingStatuses(from: defaults, keeping: model.results)
        #expect(loaded == [first.id: .done])
        // A new review replaces the findings: their statuses go.
        #expect(AIReviewModel.loadFindingStatuses(from: defaults, keeping: [:]).isEmpty)
    }
}
