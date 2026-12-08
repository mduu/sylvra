import Foundation
import Testing

@testable import FeatureAIReview

/// What to remember shows each fact once, also when several agents said it in other words.
struct TakeawayDuplicatesTests {
    private func knowledge(_ texts: [String], level: KnowledgeLevel = .notable) -> AgentReviewOutput.Knowledge {
        let json = """
            {"level":"\(level.rawValue)","takeaways":[\(texts.map { #"{"kind":"domain","text":"\#($0)"}"# }
                .joined(separator: ","))]}
            """
        // A fixture: the JSON is written above.
        return try! JSONDecoder().decode(AgentReviewOutput.Knowledge.self, from: Data(json.utf8))
    }

    @Test func theMergerFoldsAccentsAndKeepsCandidatesForTheConsolidation() {
        let merged = ReviewMerger.overallKnowledge([
            knowledge(["Die Gebühr wird pro Rechnung berechnet."]),
            knowledge(["Die Gebuhr wird pro Rechnung berechnet."]),
            knowledge([
                "Invoices round VAT once.", "Exports stream rows lazily.", "Customers choose currencies freely.",
                "Refunds require manager approval.", "Webhooks retry thrice.", "Passwords expire yearly.",
                "Shipping labels print automatically.", "Reports cache hourly.", "Coupons stack never.",
            ]),
        ])
        #expect(merged?.takeaways.filter { $0.text.hasPrefix("Die Geb") }.count == 1)
        #expect(merged?.takeaways.count == KnowledgeAssessment.maxTakeaways * 2)
    }

    @Test func theConsolidationKeepsOneTakeawayPerGroup() {
        var result = ReviewResult(summary: "s")
        result.knowledge = KnowledgeAssessment(
            level: .notable,
            takeaways: [
                Takeaway("VAT is now rounded per invoice.", kind: .domain),
                Takeaway("Exports stream rows.", kind: .technical),
                Takeaway("Die MwSt wird neu pro Rechnung gerundet.", kind: .domain),
            ])
        let prompt = FindingConsolidator.prompt(for: result, groupsFindings: false, groupsTakeaways: true)
        #expect(prompt.contains("[2] domain · Die MwSt wird neu pro Rechnung gerundet."))
        #expect(prompt.contains(#""takeaways": [[0, 2]]"#))
        let groups = FindingConsolidator.Groups(takeaways: [[2, 0], [1, 7]])
        #expect(
            FindingConsolidator.apply(groups, to: result).knowledge?.takeaways.map(\.text) == [
                "VAT is now rounded per invoice.", "Exports stream rows.",
            ])
    }

    @MainActor @Test func theEngineCombinesTakeawaysOfSeveralShards() async {
        let provider = TakeawayProvider()
        let settings = ReviewSettings(models: ["opus"], maxParallelAgents: 2, shardThreshold: 1)
        let files = ["Billing/Invoice/A.swift", "Export/Csv/B.swift"].map { path in
            ReviewableFile(
                path: path, patch: "@@ -0,0 +1 @@\n+x", changedNewLines: [1], visibleNewLines: [1], isNoise: false)
        }
        var input = ReviewEngine.Input(
            files: files, title: "t", body: "", settings: settings, workingDirectory: nil)
        input.settings.checksAcrossShards = false
        let result = await ReviewEngine(provider: provider).run(input) { _ in }
        // The shards finish in any order: one of the two wordings stays.
        #expect(result.knowledge?.takeaways.count == 1)
        #expect(await provider.chats == 1)
    }
}

/// Each shard says the same fact in its own words; the consolidation groups them.
private actor TakeawayProvider: AgentProvider {
    nonisolated let name = "Claude Code"
    private(set) var chats = 0

    nonisolated func detectVersion() async -> String? { "test" }

    func chat(_ request: ChatRequest) async throws -> ChatReply {
        chats += 1
        return ChatReply(text: #"{"takeaways": [[0, 1]]}"#, sessionID: nil)
    }

    nonisolated func review(_ request: ReviewRequest) async throws -> AgentReviewOutput {
        let text =
            request.shard.files.first?.path.hasPrefix("Billing") == true
            ? "VAT is now rounded per invoice." : "Rounding of the tax happens once for the whole bill."
        let json = """
            {"summary":"s","findings":[],"patterns":[],\
            "knowledge":{"level":"notable","takeaways":[{"kind":"domain","text":"\(text)"}]}}
            """
        return try JSONDecoder().decode(AgentReviewOutput.self, from: Data(json.utf8))
    }
}
