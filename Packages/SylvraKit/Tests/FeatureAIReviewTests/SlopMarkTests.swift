import Foundation
import SylvraCore
import Testing

@testable import FeatureAIReview

/// Signs of slop in the diff: one mark per place, below its last line, with a comment to start from.
@MainActor
struct SlopMarkTests {
    private let id = PullRequestID(owner: "acme", repository: "billing", number: 1234)

    private func reviewed() async -> AIReviewModel {
        let defaults = UserDefaults(suiteName: "sylvra-slop-\(UUID().uuidString)") ?? .standard
        let model = AIReviewModel(
            engine: ReviewEngine(provider: DemoAgentProvider(delay: .zero)),
            files: { _ in
                [
                    ReviewableFile(
                        path: "Sources/Export/CSVEncoder.swift", patch: "@@ -0,0 +1,12 @@\n+x",
                        changedNewLines: Set(1...12), visibleNewLines: Set(1...12), isNoise: false),
                    ReviewableFile(
                        path: "Tests/BillingTests/InvoiceServiceTests.swift", patch: "@@ -12,4 +12,10 @@\n+x",
                        changedNewLines: Set(15...19), visibleNewLines: Set(12...21), isNoise: false),
                ]
            },
            workspace: { _ in nil }, defaults: defaults)
        await model.run(id, title: "Add invoice export", body: "")
        return model
    }

    @Test func eachPlaceOfASignIsMarkedBelowItsLine() async {
        let model = await reviewed()
        let marks = model.slopMarks(for: id)
        #expect(
            marks.map(\.location.path) == [
                "Sources/Export/CSVEncoder.swift", "Tests/BillingTests/InvoiceServiceTests.swift",
            ])
        let below = model.slopMarks(endingAt: "Sources/Export/CSVEncoder.swift", line: 3, for: id)
        #expect(below.map(\.sign.title) == ["Doc comment promises more than the code does"])
        #expect(model.slopMarks(endingAt: "Sources/Export/CSVEncoder.swift", line: 4, for: id).isEmpty)
        #expect(model.slopMarks(for: nil).isEmpty)
    }

    @Test func theCommentIsTheModelsElseTheSignAndWhy() {
        #expect(SlopSign(title: "t", rationale: "r", comment: "  Please escape.\n").commentBody == "Please escape.")
        #expect(
            SlopSign(title: "Tests assert nothing", rationale: "Mocks only.").commentBody
                == "Tests assert nothing: Mocks only.")
        #expect(SlopSign(title: "t", rationale: "", comment: " ").commentBody == "t")
    }

    @Test func signsFromOlderReviewsLoadWithoutAComment() throws {
        let json = #"{"title":"t","rationale":"r","evidence":[]}"#
        let sign = try JSONDecoder().decode(SlopSign.self, from: Data(json.utf8))
        #expect(sign.comment == nil)
    }
}
