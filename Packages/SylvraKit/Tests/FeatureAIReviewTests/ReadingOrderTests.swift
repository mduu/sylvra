import Foundation
import SylvraCore
import Testing

@testable import FeatureAIReview

/// The reading order follows the change's flow; several agents' orders are put into one.
struct ReadingOrderTests {
    private let steps = [
        ReadingStep(path: "Billing/InvoiceService.swift", reason: "called by the endpoint", isRisky: true),
        ReadingStep(path: "Api/ExportEndpoint.swift", reason: "entry: export endpoint"),
        ReadingStep(path: "Billing/InvoiceServiceTests.swift", reason: "tests"),
    ]

    @Test func theReviewPromptAsksToFollowTheProgramOrDataFlow() {
        let file = ReviewableFile(
            path: "a.swift", patch: "@@ -1 +1 @@\n+x", changedNewLines: [1], visibleNewLines: [1], isNoise: false)
        let request = ReviewRequest(
            pullRequestTitle: "t", pullRequestBody: "", shard: .init(name: "Whole PR", files: [file]),
            repositoryContext: [], history: [], model: "opus", effort: "high", language: "English",
            workingDirectory: nil)
        let prompt = request.prompt
        #expect(prompt.contains("Follow the program flow"))
        #expect(prompt.contains("follow the data flow"))
        #expect(!prompt.contains("risky areas first"))
    }

    @Test func reordersByTheAnswerAndKeepsWhatItLeftOut() {
        #expect(
            FindingConsolidator.reorder(steps, by: [1, 0, 2]).map(\.path) == [steps[1], steps[0], steps[2]].map(\.path))
        // Unknown and repeated numbers are ignored; a file left out keeps its place after the others.
        #expect(
            FindingConsolidator.reorder(steps, by: [1, 1, 9]).map(\.path) == [steps[1], steps[0], steps[2]].map(\.path))
        #expect(FindingConsolidator.reorder(steps, by: []) == steps)
    }

    @Test func onlyTheReadingOrderIsAskedForWhenOneModelReviewedSeveralShards() {
        var result = ReviewResult(
            summary: "Adds a CSV export.", findings: [], patterns: [], history: [], readingOrder: steps, risk: nil)
        result.overall = []
        let prompt = FindingConsolidator.prompt(for: result, groupsFindings: false, ordersReading: true)
        #expect(prompt.contains("[1] Api/ExportEndpoint.swift — entry: export endpoint"))
        #expect(prompt.contains("[0] Billing/InvoiceService.swift — called by the endpoint (risky)"))
        #expect(prompt.contains(#"{"readingOrder": [2, 0, 1]}"#))
        #expect(!prompt.contains("Group the entries"))
        let applied = FindingConsolidator.apply(.init(readingOrder: [1, 0, 2]), to: result)
        #expect(applied.readingOrder.first?.path == "Api/ExportEndpoint.swift")
    }

    @MainActor @Test func theEngineOrdersTheFilesOfSeveralShardsAsOne() async throws {
        let provider = ShardOrderProvider(answer: #"{"readingOrder": [2, 0, 1, 3]}"#)
        let settings = ReviewSettings(models: ["opus"], maxParallelAgents: 2, shardThreshold: 1)
        let files = [
            "Api/Export/Endpoint.swift", "Api/Export/Request.swift", "Billing/Invoice/Service.swift",
            "Billing/Invoice/Tests.swift",
        ].map {
            ReviewableFile(
                path: $0, patch: "@@ -1 +1 @@\n+x", changedNewLines: [1], visibleNewLines: [1], isNoise: false)
        }
        let input = ReviewEngine.Input(files: files, title: "t", body: "", settings: settings, workingDirectory: nil)
        var steps: [String: ReviewEngine.Progress] = [:]
        let result = await ReviewEngine(provider: provider).run(input) { steps[$0.id] = $0 }
        let step = try #require(steps[ReviewEngine.consolidationID])
        #expect(step.state == .done)
        #expect(step.title == "Ordering the files")
        #expect(await provider.chats == 1)
        // The answer's order, by the merged order's numbers.
        let merged = await provider.mergedOrder
        #expect(result.readingOrder.map(\.path) == [2, 0, 1, 3].map { merged[$0] })
    }
}

/// Each shard orders its own files; the chat answers with `answer` and records the order it was given.
private actor ShardOrderProvider: AgentProvider {
    nonisolated let name = "Claude Code"
    let answer: String
    private(set) var chats = 0
    private(set) var mergedOrder: [String] = []

    init(answer: String) { self.answer = answer }

    nonisolated func detectVersion() async -> String? { "test" }

    func chat(_ request: ChatRequest) async throws -> ChatReply {
        chats += 1
        mergedOrder = request.message.split(separator: "\n").compactMap { line in
            guard line.hasPrefix("["), let path = line.split(separator: " ").dropFirst().first else { return nil }
            return String(path)
        }
        return ChatReply(text: answer, sessionID: nil, tokens: TokenUsage(input: 900, output: 100))
    }

    nonisolated func review(_ request: ReviewRequest) async throws -> AgentReviewOutput {
        let order = request.shard.files.map { #"{"path":"\#($0.path)","reason":"r"}"# }.joined(separator: ",")
        let json = #"{"summary":"s","findings":[],"patterns":[],"readingOrder":[\#(order)]}"#
        return try JSONDecoder().decode(AgentReviewOutput.self, from: Data(json.utf8))
    }
}
