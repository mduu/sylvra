import Foundation
import Testing

@testable import FeatureAIReview

/// Each model reviews with its own effort (e.g. Opus high, Fable medium).
struct ModelEffortTests {
    @Test func aModelWithoutItsOwnEffortUsesTheGeneralOne() {
        var settings = ReviewSettings(models: ["opus", "fable"], effort: "high")
        #expect(settings.effortSummary == "high")
        settings.setEffort("medium", for: "fable")
        #expect(settings.effort(for: "opus") == "high")
        #expect(settings.effort(for: "fable") == "medium")
        #expect(settings.effortSummary == "opus high + fable medium")
    }

    @Test func settingsSavedBeforeEffortsPerModelStillLoad() throws {
        let json =
            #"{"models":["opus"],"effort":"xhigh","maxParallelAgents":3,"shardThreshold":400,"agentLanguage":"German"}"#
        let settings = try JSONDecoder().decode(ReviewSettings.self, from: Data(json.utf8))
        #expect(settings.effort(for: "opus") == "xhigh")
        #expect(settings.modelEfforts.isEmpty)
        var updated = settings
        updated.setEffort("low", for: "opus")
        let roundTrip = try JSONDecoder().decode(ReviewSettings.self, from: JSONEncoder().encode(updated))
        #expect(roundTrip == updated)
    }

    @MainActor @Test func theEngineRunsEachModelWithItsEffort() async {
        var settings = ReviewSettings(models: ["opus", "fable"], effort: "high")
        settings.setEffort("medium", for: "fable")
        let file = ReviewableFile(
            path: "a.swift", patch: "@@ -1 +1 @@\n+x", changedNewLines: [1], visibleNewLines: [1], isNoise: false)
        let provider = EffortRecorder()
        _ = await ReviewEngine(provider: provider).run(
            .init(files: [file], title: "t", body: "", settings: settings, workingDirectory: nil)
        ) { _ in }
        #expect(await provider.efforts == ["fable": "medium", "opus": "high"])
    }
}

private actor EffortRecorder: AgentProvider {
    nonisolated let name = "Claude Code"
    private(set) var efforts: [String: String] = [:]

    nonisolated func detectVersion() async -> String? { "test" }

    func chat(_ request: ChatRequest) async throws -> ChatReply { ChatReply(text: "{}", sessionID: nil) }

    func review(_ request: ReviewRequest) async throws -> AgentReviewOutput {
        efforts[request.model] = request.effort
        return try JSONDecoder().decode(
            AgentReviewOutput.self, from: Data(#"{"summary":"s","findings":[],"patterns":[]}"#.utf8))
    }
}
