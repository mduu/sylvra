import Foundation
import SylvraCore
import Testing

@testable import FeatureDelivery

private let id = PullRequestID(owner: "acme", repository: "billing", number: 7)

/// Counts the checks asked for; answers healthy, or fails when told to.
private final class CountingVerifier: DeliveryVerifying, @unchecked Sendable {
    var stages: [String] = []
    var fails = false

    func verify(_ request: VerificationRequest) async throws -> StageVerification {
        stages.append(request.stage.name)
        if fails { throw NSError(domain: "test", code: 1, userInfo: [NSLocalizedDescriptionKey: "no agent"]) }
        return StageVerification(
            stageID: request.stage.id, stageName: request.stage.name, verdict: .healthy, summary: "Fine.",
            isSecondLook: request.isSecondLook)
    }
}

private struct FixedDelivery: DeliveryLoading {
    let delivery: Delivery
    func loadDelivery(for id: PullRequestID) async throws -> Delivery? { delivery }
    func approve(_ approval: DeliveryStage.Approval) async throws {}
    func loadLog(jobID: Int, in id: PullRequestID) async throws -> String { "" }
}

/// A delivery whose dev stage finished `ago` seconds before now.
private func deployed(_ ago: TimeInterval, state: StageState = .succeeded, now: Date) -> Delivery {
    var dev = DeliveryStage(id: "dev", name: "dev", kind: .environment, workflow: "CI", state: state)
    dev.finishedAt = now - ago
    return Delivery(
        pullRequest: id, title: "Fix VAT rounding", mergeCommitSHA: "abc123", mergedAt: now - ago - 60,
        stages: [dev])
}

@MainActor
struct AutoCheckTests {
    /// Regression: a delivery first seen when its stage was already through was never checked (only a change
    /// of state seen by Sylvra planned a check).
    @Test func aStageThroughBeforeSylvraSawItIsCheckedToo() async {
        let now = Date()
        let verifier = CountingVerifier()
        let model = DeliveryModel(loader: FixedDelivery(delivery: deployed(600, now: now)), verifier: verifier)
        model.verifiesAutomatically = true
        model.follow(id)
        await model.refreshFollowed(now: now)
        #expect(verifier.stages == ["dev"])
        // Checked since it finished: not again.
        await model.refreshFollowed(now: now + 30)
        #expect(verifier.stages == ["dev"])
    }

    @Test func aFailedCheckIsNotRetriedOnEveryReload() async {
        let now = Date()
        let verifier = CountingVerifier()
        verifier.fails = true
        let model = DeliveryModel(
            loader: FixedDelivery(delivery: deployed(60, state: .failed, now: now)), verifier: verifier)
        model.verifiesAutomatically = true
        model.follow(id)
        await model.refreshFollowed(now: now)
        await model.refreshFollowed(now: now + 30)
        #expect(verifier.stages == ["dev"])
    }

    @Test func aStageThroughForMoreThanADayIsLeftAlone() async {
        let now = Date()
        let verifier = CountingVerifier()
        let model = DeliveryModel(
            loader: FixedDelivery(delivery: deployed(DeliveryModel.followLimit + 60, now: now)), verifier: verifier)
        model.verifiesAutomatically = true
        await model.load(id)
        model.startDueVerifications(for: id, now: now)
        #expect(model.verificationTasks.isEmpty)
        #expect(verifier.stages.isEmpty)
    }

    /// A shown delivery checks a deployed stage once it has settled, counted from the stage's end.
    @Test func aShownStageIsCheckedOnceItHasSettled() async {
        let now = Date()
        let verifier = CountingVerifier()
        let model = DeliveryModel(loader: FixedDelivery(delivery: deployed(60, now: now)), verifier: verifier)
        model.verifiesAutomatically = true
        await model.load(id)
        model.startDueVerifications(for: id, now: now)
        #expect(model.verificationTasks.isEmpty)
        model.startDueVerifications(for: id, now: now + DeliveryModel.verificationDelay)
        for task in model.verificationTasks.values { await task.value }
        #expect(verifier.stages == ["dev"])
    }
}
