import Foundation
import Testing

@testable import FeatureAIReview

/// A split pull request gets one more agent that sees all parts and looks for problems spanning them.
struct AcrossShardsTests {
    private static func file(_ path: String, lines: Int = 1) -> ReviewableFile {
        let patch = "@@ -0,0 +1,\(lines) @@\n" + (1...lines).map { "+line \($0)" }.joined(separator: "\n")
        return ReviewableFile(
            path: path, patch: patch, changedNewLines: Set(1...lines), visibleNewLines: Set(1...lines), isNoise: false)
    }

    private static let shards = [
        ShardPlanner.Shard(name: "Api", files: [file("Api/Export.swift")]),
        ShardPlanner.Shard(name: "Billing", files: [file("Billing/Invoice.swift")]),
    ]

    @Test func runsFirstOnlyWhenThePullRequestIsSplit() {
        let jobs = ReviewEngine.jobs(shards: Self.shards, models: ["opus", "fable"], acrossShards: true)
        // With Fable selected, Fable rates the whole change.
        #expect(jobs.map(\.id) == ["across#fable", "0#opus", "0#fable", "1#opus", "1#fable"])
        #expect(jobs.first?.shard.files.map(\.path) == ["Api/Export.swift", "Billing/Invoice.swift"])
        // Without Fable, the first model.
        #expect(
            ReviewEngine.jobs(shards: Self.shards, models: ["opus", "sonnet"], acrossShards: true).first?.id
                == "across#opus")
        #expect(ReviewEngine.jobs(shards: [Self.shards[0]], models: ["opus"], acrossShards: true).count == 1)
        #expect(ReviewEngine.jobs(shards: Self.shards, models: ["opus"], acrossShards: false).count == 2)
    }

    @Test func itsPromptListsTheShardsAndAsksOnlyForWhatSpansThem() {
        var request = ReviewRequest(
            pullRequestTitle: "t", pullRequestBody: "",
            shard: .init(name: "Across shards", files: Self.shards.flatMap(\.files)),
            repositoryContext: [], history: [], model: "opus", effort: "high", language: "English",
            workingDirectory: nil)
        request.acrossShards = Self.shards
        let prompt = request.prompt
        #expect(prompt.contains("problems that span shards"))
        #expect(prompt.contains("- Billing: Billing/Invoice.swift"))
        #expect(prompt.contains("### Api/Export.swift"))
        #expect(!prompt.contains("Review ONLY the files of this shard"))
    }

    @Test func cutsLongPatchesSoTheWholeChangeFits() {
        let excerpts = ReviewRequest.excerpts(of: [Self.file("a.swift", lines: 2_000)], budget: 4_000)
        #expect(excerpts.count < 4_500)
        #expect(excerpts.contains("more lines: read the file in the repository"))
        #expect(!ReviewRequest.excerpts(of: [Self.file("b.swift", lines: 3)]).contains("more lines"))
    }

    @Test func settingsSavedBeforeTheOptionCheckAcrossShards() throws {
        let json =
            #"{"models":["opus"],"effort":"high","maxParallelAgents":3,"shardThreshold":400,"agentLanguage":"German"}"#
        #expect(try JSONDecoder().decode(ReviewSettings.self, from: Data(json.utf8)).checksAcrossShards)
    }

    @MainActor @Test func itsSummaryIsTheWholeChangesAndItsFindingsCount() async throws {
        let provider = ShardsProvider()
        let settings = ReviewSettings(models: ["opus"], maxParallelAgents: 3, shardThreshold: 1)
        let files = [Self.file("Api/Export/Endpoint.swift"), Self.file("Billing/Invoice/Service.swift")]
        var steps: [String: ReviewEngine.Progress] = [:]
        let result = await ReviewEngine(provider: provider).run(
            .init(files: files, title: "t", body: "", settings: settings, workingDirectory: nil)
        ) { steps[$0.id] = $0 }
        #expect(steps["across#opus"]?.state == .done)
        #expect(result.summary == "The whole change.")
        #expect(result.findings.map(\.title) == ["Caller not adapted"])
        #expect(await provider.acrossRequests == 1)
    }
}

/// Shards answer with their part; the pass across shards with the whole and one finding.
private actor ShardsProvider: AgentProvider {
    nonisolated let name = "Claude Code"
    private(set) var acrossRequests = 0

    nonisolated func detectVersion() async -> String? { "test" }

    func chat(_ request: ChatRequest) async throws -> ChatReply { ChatReply(text: "{}", sessionID: nil) }

    func review(_ request: ReviewRequest) async throws -> AgentReviewOutput {
        let json: String
        if request.acrossShards != nil {
            acrossRequests += 1
            json = """
                {"summary":"The whole change.","findings":[{"path":"Billing/Invoice/Service.swift","startLine":1,\
                "endLine":1,"severity":"major","category":"bug","title":"Caller not adapted","rationale":"r",\
                "confidence":0.9}],"patterns":[]}
                """
        } else {
            json = #"{"summary":"Part \#(request.shard.name).","findings":[],"patterns":[]}"#
        }
        return try JSONDecoder().decode(AgentReviewOutput.self, from: Data(json.utf8))
    }
}
