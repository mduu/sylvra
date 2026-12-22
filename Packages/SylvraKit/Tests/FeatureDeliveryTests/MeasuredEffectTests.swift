import Foundation
import SylvraCore
import Testing

@testable import FeatureDelivery

private let id = PullRequestID(owner: "acme", repository: "billing", number: 7)
private let now = Date(timeIntervalSince1970: 1_800_000_000)

private func delivery(_ states: [(String, StageState)]) -> Delivery {
    Delivery(
        pullRequest: id, title: "Fix VAT rounding", mergeCommitSHA: "abc123", mergedAt: now,
        stages: states.map {
            DeliveryStage(
                id: $0.0, name: $0.0, kind: $0.0 == "build" ? .build : .environment, workflow: "CI", state: $0.1)
        })
}

struct MeasuredEffectTests {
    /// The effect check with figures stands out as the measured effect; the rest is listed problems first.
    @Test func theMeasuredEffectLeadsAndProblemsComeFirst() throws {
        let json = Data(
            """
            {"verdict":"problems","summary":"s","intent":"i","notChecked":[],"checks":[
            {"title":"Deployed","outcome":"ok","finding":"f"},
            {"title":"Effect","outcome":"ok","finding":"f","before":"14","after":"0","isEffect":true},
            {"title":"Export","outcome":"unchecked","finding":"f"},
            {"title":"Errors","outcome":"problem","finding":"f"}]}
            """.utf8)
        let stage = DeliveryStage(id: "dev", name: "dev", kind: .environment, workflow: "CI", state: .succeeded)
        let request = VerificationRequest(
            pullRequest: id, title: "t", body: "", delivery: delivery([("dev", .succeeded)]), stage: stage,
            monitoringNotes: "", isSecondLook: false)
        let result = try VerificationPrompt.decode(json, for: request)
        #expect(result.measuredEffect?.title == "Effect")
        #expect(result.listedChecks.map(\.title) == ["Errors", "Export", "Deployed"])
        // Without figures there is nothing measured to show.
        let plain = StageVerification.Check(title: "Effect", outcome: .ok, finding: "f", isEffect: true)
        #expect(plain.isEffect && plain.before == nil)
    }

    /// Regression: long figures (sentences) stood inline at a fixed width and widened the column over the jobs.
    @Test func onlyShortFiguresStandInline() {
        let short = StageVerification.Check(
            title: "t", outcome: .ok, finding: "f", before: "14 matches", after: "0 matches", isEffect: true)
        let long = StageVerification.Check(
            title: "t", outcome: .ok, finding: "f", before: "Switch true; 5 UserEngagedHandler, 5 POST",
            after: "Switch false; 2 UserEngagedHandler, 0 POST", isEffect: true)
        #expect(MeasuredEffectView.fitsInline(short))
        #expect(!MeasuredEffectView.fitsInline(long))
    }
}
