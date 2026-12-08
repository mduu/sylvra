import Foundation
import SylvraCore
import Testing

@testable import FeatureAIReview

/// Hints for the reviewers of a pull request: kept for every run of it, passed to the agents.
@MainActor
struct ReviewHintsTests {
    private let id = PullRequestID(owner: "acme", repository: "billing", number: 7)

    @Test func hintsAreKeptPerPullRequestAndGoToEveryRun() async throws {
        let defaults = try #require(UserDefaults(suiteName: "hints-\(UUID().uuidString)"))
        let provider = HintRecorder()
        let model = AIReviewModel(
            engine: ReviewEngine(provider: provider),
            files: { _ in
                [
                    ReviewableFile(
                        path: "a.swift", patch: "@@ -1 +1 @@\n+x", changedNewLines: [1], visibleNewLines: [1],
                        isNoise: false)
                ]
            },
            workspace: { _ in nil }, defaults: defaults)
        model.setHints(["  Could this be done with fewer changed files?  ", "", "Is the cache thread-safe?"], for: id)
        #expect(model.hints(for: id) == ["Could this be done with fewer changed files?", "Is the cache thread-safe?"])
        #expect(model.hints(for: PullRequestID(owner: "acme", repository: "billing", number: 8)).isEmpty)
        await model.run(id, title: "t", body: "")
        #expect(await provider.hints == ["Could this be done with fewer changed files?", "Is the cache thread-safe?"])
        #expect(model.results[id]?.hints.map(\.hint) == model.hints(for: id))

        // Kept for the next launch; empty hints remove them.
        let reopened = AIReviewModel(
            engine: ReviewEngine(provider: provider), files: { _ in [] }, workspace: { _ in nil }, defaults: defaults)
        #expect(reopened.hints(for: id).count == 2)
        reopened.setHints([" "], for: id)
        #expect(reopened.hints(for: id).isEmpty)
    }

    @Test func theMenuAndTheInspectorOpenTheSheetForThePullRequest() {
        let model = AIReviewModel(
            engine: ReviewEngine(provider: DemoAgentProvider(delay: .zero)), files: { _ in [] },
            workspace: { _ in nil }, defaults: UserDefaults(suiteName: "hints-\(UUID().uuidString)")!)
        model.editHints(for: id)
        #expect(model.editingHintsFor == id)
    }
}

/// Records the hints the agent was given; answers each.
private actor HintRecorder: AgentProvider {
    nonisolated let name = "Claude Code"
    private(set) var hints: [String] = []

    nonisolated func detectVersion() async -> String? { "test" }

    func chat(_ request: ChatRequest) async throws -> ChatReply { ChatReply(text: "{}", sessionID: nil) }

    func review(_ request: ReviewRequest) async throws -> AgentReviewOutput {
        hints = request.hints
        let answers = request.hints.map { #"{"hint":"\#($0)","answer":"Yes."}"# }.joined(separator: ",")
        let json = #"{"summary":"s","findings":[],"patterns":[],"hints":[\#(answers)]}"#
        return try JSONDecoder().decode(AgentReviewOutput.self, from: Data(json.utf8))
    }
}
