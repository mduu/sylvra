import Foundation
import SylvraCore
import Testing

@testable import FeatureAIReview

@MainActor
struct ChatFocusTests {
    private let id = PullRequestID(owner: "acme", repository: "billing", number: 1234)

    /// Every way into the chat leaves the cursor in its input, ready for the question.
    @Test func askingPutsTheCursorIntoTheInput() {
        let chat = AIChatModel(
            provider: DemoAgentProvider(), settings: { _ in ReviewSettings() }, prContext: { _ in "" },
            workspace: { _ in nil })
        chat.ask(aboutFinding: "Rounding drift", for: id)
        #expect(chat.inputFocusRequest == 1)
        chat.prepareDiscussion(
            AIChatModel.CodeSnippet(location: CodeLocation(path: "a.swift", line: 3, side: .right), text: "x"), for: id)
        chat.requestInputFocus()
        #expect(chat.inputFocusRequest == 3)
    }
}
