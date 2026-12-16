import Foundation
import Observation
import SylvraCore
import Testing

@testable import FeatureReview

@MainActor
struct DraftObservationTests {
    /// Regression: every visible diff line asks whether the draft sits below it; typing redrew them all.
    @Test func typingDoesNotTouchTheLinesObservingTheDraftsPlace() {
        let model = ReviewScreenModel(service: DemoReviewService(snapshot: DemoReviewService.sample()))
        let location = CodeLocation(path: "Sources/App.swift", line: 12, side: .right)
        model.startComment(at: location, lineText: "let total = 0")

        let linesChanged = Flag()
        withObservationTracking {
            _ = model.isDraftAnchored(at: location)
            _ = model.isComposing
        } onChange: {
            linesChanged.set()
        }
        model.draft?.body = "Why zero?"
        #expect(!linesChanged.isSet)
        #expect(model.isDraftAnchored(at: location))
    }

    @Test func movingOrCancellingTheDraftUpdatesItsPlace() {
        let model = ReviewScreenModel(service: DemoReviewService(snapshot: DemoReviewService.sample()))
        let first = CodeLocation(path: "Sources/App.swift", line: 12, side: .right)
        let other = CodeLocation(path: "Sources/Other.swift", line: 3, side: .right)
        model.startComment(at: first, lineText: "a")
        model.startComment(at: other, lineText: "b")
        #expect(model.isDraftAnchored(at: other))
        #expect(!model.isDraftAnchored(at: first))
        model.cancelDraft()
        #expect(!model.isComposing)
    }
}

/// Set from `onChange`, which may run on any thread.
private final class Flag: @unchecked Sendable {
    private let lock = NSLock()
    private var value = false
    var isSet: Bool { lock.withLock { value } }
    func set() { lock.withLock { value = true } }
}
