import Foundation
import Testing

@testable import FeatureAIReview

/// Flows before and after, moves and contracts: checked, merged, laid out and written as Markdown.
struct ChangeVisualsTests {
    private let opus = AgentSource(provider: "Claude Code", model: "opus", effort: "high")
    private let fable = AgentSource(provider: "Claude Code", model: "fable", effort: "high")

    private func file(_ path: String, previousPath: String? = nil) -> ReviewableFile {
        var file = ReviewableFile(
            path: path, patch: "@@ -1 +1 @@\n+x", changedNewLines: Set(1...5), visibleNewLines: Set(1...8),
            isNoise: false)
        file.previousPath = previousPath
        return file
    }

    private func output(visuals: String) throws -> AgentReviewOutput {
        try JSONDecoder().decode(
            AgentReviewOutput.self,
            from: Data(#"{"summary":"s","findings":[],"patterns":[],"visuals":\#(visuals)}"#.utf8))
    }

    private static let exportFlow = """
        {"title":"Invoice export","kind":"control","summary":"CSV next to JSON.","nodes":[\
        {"id":"a","label":"Endpoint","kind":"entry","change":"changed","path":"a.swift","line":3},\
        {"id":"b","label":"CSVEncoder","kind":"function","change":"added","path":"gone.swift","line":1},\
        {"id":"b","label":"Duplicate id","change":"added"},\
        {"id":"c","label":"JSONEncoder","kind":"wizard"}],\
        "edges":[{"from":"a","to":"b","label":"csv","change":"added"},{"from":"a","to":"c"},\
        {"from":"a","to":"nowhere"},{"from":"a","to":"a"}]}
        """

    @Test func flowsAreCheckedAgainstTheirNodesAndTheDiff() throws {
        let raw = try output(visuals: #"{"flows":[\#(Self.exportFlow)]}"#)
        let visuals = try #require(ReviewMerger.merge([(raw, opus)], files: [file("a.swift")]).visuals)
        let flow = try #require(visuals.flows.first)
        #expect(flow.nodes.map(\.id) == ["a", "b", "c"])
        #expect(flow.edges.map(\.to) == ["b", "c"])
        // Unknown kinds fall back, places only in files of the pull request.
        #expect(flow.nodes[2].kind == .component)
        #expect(flow.nodes[0].location?.startLine == 3)
        #expect(flow.nodes[1].location == nil)
        #expect(flow.counts[.added] == 2)
    }

    @Test func aFlowWithoutAChangeOrEdgesIsLeftOut() throws {
        let unchanged = """
            {"title":"Same","nodes":[{"id":"a","label":"A"},{"id":"b","label":"B"}],"edges":[{"from":"a","to":"b"}]}
            """
        let lonely = #"{"title":"Lonely","nodes":[{"id":"a","label":"A","change":"added"}],"edges":[]}"#
        let raw = try output(visuals: #"{"flows":[\#(unchanged),\#(lonely)]}"#)
        #expect(ReviewMerger.merge([(raw, opus)], files: [file("a.swift")]).visuals == nil)
    }

    @Test func severalModelsDrawTheSameFlowOnce() throws {
        let renamed = Self.exportFlow.replacingOccurrences(of: "Invoice export", with: "invoice export")
        let result = ReviewMerger.merge(
            [
                (try output(visuals: #"{"flows":[\#(Self.exportFlow)]}"#), opus),
                (try output(visuals: #"{"flows":[\#(renamed)]}"#), fable),
            ], files: [file("a.swift")])
        #expect(result.visuals?.flows.count == 1)
    }

    @Test func contractsMergeTheirMembersAndBreakingOnesComeFirst() throws {
        let first = try output(
            visuals: """
                {"contracts":[{"name":"Config","kind":"config","summary":"New key.","breaking":false,\
                "members":[{"name":"timeout","change":"added","after":"Int"}]},\
                {"name":"InvoiceAPI","kind":"interface","summary":"s","breaking":false,"path":"a.swift","line":2,\
                "members":[{"name":"export","change":"changed","before":"() -> String","after":"() -> Data"}]}]}
                """)
        let second = try output(
            visuals: """
                {"contracts":[{"name":"invoiceapi","kind":"interface","summary":"s","breaking":false,\
                "members":[{"name":"export","change":"changed"},\
                {"name":"total","change":"removed","before":"var total: Double","breaking":true}]},\
                {"name":"","kind":"other","summary":"nameless","breaking":true,"members":[]}]}
                """)
        let visuals = try #require(
            ReviewMerger.merge([(first, opus), (second, fable)], files: [file("a.swift")]).visuals)
        #expect(visuals.contracts.map(\.name) == ["InvoiceAPI", "Config"])
        let api = visuals.contracts[0]
        #expect(api.isBreaking)
        #expect(api.members.map(\.name) == ["export", "total"])
        #expect(api.members[0].before == "() -> String")
        #expect(api.location?.path == "a.swift")
    }

    @Test func gitRenamesIntoAnotherFolderAreMoves() {
        let files = [
            file("Sources/Billing/Rounding/Rounding.swift", previousPath: "Sources/Billing/Rounding.swift"),
            file("Sources/Billing/Rounding/Tax.swift", previousPath: "Sources/Billing/Tax.swift"),
            file("Sources/Billing/Total.swift", previousPath: "Sources/Billing/Sum.swift"),
            file("Sources/Billing/New.swift"),
        ]
        let moves = ChangeVisuals.renames(in: files)
        #expect(moves.count == 1)
        #expect(moves.first?.from == "Sources/Billing")
        #expect(moves.first?.to == "Sources/Billing/Rounding")
        #expect(moves.first?.items == ["Rounding.swift", "Tax.swift"])
        #expect(moves.first?.isFromGit == true)
    }

    @Test func agentMovesComeAfterGitsWithoutRepeats() throws {
        let raw = try output(
            visuals: """
                {"moves":[{"kind":"namespace","from":"Billing.Export","to":"Export","items":["CSV"]},\
                {"kind":"namespace","from":"billing.export","to":"export"},{"kind":"type","from":"A","to":"A"}]}
                """)
        let files = [file("New/a.swift", previousPath: "Old/a.swift")]
        let moves = try #require(ReviewMerger.merge([(raw, opus)], files: files).visuals?.moves)
        #expect(moves.map(\.from) == ["Old", "Billing.Export"])
        #expect(moves[1].kind == .namespace)
    }

    @Test func olderReviewsWithoutVisualsStillLoad() throws {
        let json = #"{"summary":"s","findings":[],"patterns":[],"history":[]}"#
        #expect(try JSONDecoder().decode(ReviewResult.self, from: Data(json.utf8)).visuals == nil)
        var result = ReviewResult(summary: "s")
        result.visuals = .preview
        let decoded = try JSONDecoder().decode(ReviewResult.self, from: JSONEncoder().encode(result))
        #expect(decoded.visuals == .preview)
    }

    // MARK: Asking for them

    @Test func onlyOneAgentPerShardDrawsAndThePassAcrossShardsWhenThereIsOne() {
        let shard = { (name: String) in ShardPlanner.Shard(name: name, files: [self.file("\(name)/a.swift")]) }
        let split = ReviewEngine.jobs(shards: [shard("A"), shard("B")], models: ["opus", "fable"], acrossShards: true)
        #expect(split.filter(\.drawsVisuals).map(\.id) == ["across#fable"])
        let perShard = ReviewEngine.jobs(
            shards: [shard("A"), shard("B")], models: ["opus", "fable"], acrossShards: false)
        #expect(perShard.filter(\.drawsVisuals).map(\.id) == ["0#opus", "1#opus"])
    }

    @Test func thePromptAsksForVisualsOnlyWhenTheAgentDraws() throws {
        var request = ReviewRequest(
            pullRequestTitle: "t", pullRequestBody: "",
            shard: .init(name: "Core", files: [file("New/a.swift", previousPath: "Old/a.swift")]),
            repositoryContext: [], history: [], model: "opus", effort: "high", language: "English",
            workingDirectory: nil)
        #expect(!request.prompt.contains("## Visuals"))
        #expect(request.prompt.contains("- Old/a.swift → New/a.swift"))
        request.drawsVisuals = true
        #expect(request.prompt.contains("## Visuals"))
        #expect(request.prompt.contains("UML sequence diagram"))
        #expect(request.prompt.contains("`relation` provides"))
        let schema = try JSONSerialization.jsonObject(with: Data(ReviewRequest.outputSchema.utf8)) as? [String: Any]
        let properties = schema?["properties"] as? [String: Any]
        #expect(properties?["visuals"] != nil)
    }

    // MARK: Layout and Markdown

    @Test func theLayoutFollowsTheEdgesFromLeftToRight() {
        let layout = FlowLayout.layout(.preview)
        #expect(layout.places["endpoint"]?.column == 0)
        #expect(layout.places["service"]?.column == 1)
        #expect(layout.places["csv"]?.column == 2)
        #expect(layout.columns == 3)
        #expect(layout.rows == 4)
        // Each node its own place.
        #expect(Set(layout.places.values).count == FlowDiagram.preview.nodes.count)
    }

    @Test func theBlendFadesTheRemovedOutAndTheAddedIn() {
        #expect(FlowDiagram.visibility(of: .added, at: 0) == 0)
        #expect(FlowDiagram.visibility(of: .added, at: 0.25) == 0.25)
        #expect(FlowDiagram.visibility(of: .removed, at: 0.25) == 0.75)
        #expect(FlowDiagram.visibility(of: .removed, at: 1) == 0)
        #expect(FlowDiagram.visibility(of: .changed, at: 0) == 1)
        // Both at once, and out of range.
        #expect(FlowDiagram.visibility(of: .removed, at: nil) == 1)
        #expect(FlowDiagram.visibility(of: .added, at: 3) == 1)
    }

    @Test func aCycleStillGetsColumns() {
        let flow = FlowDiagram(
            title: "Retry",
            nodes: [.init(id: "a", label: "A"), .init(id: "b", label: "B"), .init(id: "c", label: "C")],
            edges: [.init(from: "a", to: "b"), .init(from: "b", to: "c"), .init(from: "c", to: "a", change: .added)])
        let layout = FlowLayout.layout(flow)
        #expect(["a", "b", "c"].map { layout.places[$0]?.column } == [0, 1, 2])
    }

    @Test func markdownDrawsTheFlowsWithMermaid() {
        let text = AIReviewClipboard.visuals(.preview)
        #expect(text.contains("```mermaid\nflowchart LR"))
        #expect(text.contains(#"n0(["GET /invoices/export"]):::changed"#))
        // The removed rounding call is dashed and red.
        #expect(text.contains(#"n1 -.->|"total"| n4"#))
        #expect(text.contains("linkStyle 4 stroke:#D8435E"))
        #expect(text.contains("⚠️ Breaking · internal interface `InvoiceExporting`"))
        #expect(text.contains("`Billing.Export` → `Billing.Exports.Formats`"))
    }

    // MARK: Sequences and interfaces

    @Test func sequencesAreCheckedAndInterfacesKeepTheirRelations() throws {
        let raw = try output(
            visuals: """
                {"sequences":[{"title":"Export","summary":"s","participants":[\
                {"id":"a","label":"Controller","kind":"entry","change":"unchanged"},\
                {"id":"b","label":"Service","change":"changed","path":"a.swift","line":4},\
                {"id":"b","label":"Twice"}],\
                "messages":[{"from":"a","to":"b","label":"export()","kind":"call","change":"changed"},\
                {"from":"b","to":"b","label":"total()","kind":"call"},\
                {"from":"b","to":"ghost","label":"lost"},\
                {"from":"b","to":"a","label":"Data","kind":"reply","change":"added"}]},\
                {"title":"Unchanged","participants":[{"id":"a","label":"A"}],\
                "messages":[{"from":"a","to":"a","label":"x"},{"from":"a","to":"a","label":"y"}]}],\
                "flows":[{"title":"Encoders","kind":"interface","nodes":[{"id":"s","label":"Service"},\
                {"id":"i","label":"Encoding","kind":"interface","change":"added"},{"id":"c","label":"CSV"}],\
                "edges":[{"from":"s","to":"i","relation":"requires","change":"added"},\
                {"from":"c","to":"i","relation":"provides","change":"added"}]}]}
                """)
        let visuals = try #require(ReviewMerger.merge([(raw, opus)], files: [file("a.swift")]).visuals)
        let sequence = try #require(visuals.sequences.first)
        #expect(visuals.sequences.count == 1)
        #expect(sequence.participants.map(\.id) == ["a", "b"])
        #expect(sequence.messages.map(\.label) == ["export()", "total()", "Data"])
        #expect(sequence.messages[1].isSelfCall)
        #expect(sequence.messages[2].kind == .reply)
        #expect(sequence.participants[1].location?.startLine == 4)
        let flow = try #require(visuals.flows.first)
        #expect(flow.isInterfaceDiagram)
        #expect(flow.edges.map(\.relation) == [.requires, .provides])
        // Logic first, then the flows.
        #expect(visuals.diagrams.map(\.kind) == [.control, .interface])
    }

    @Test func messagesSlideFromTheirOldRowToTheirNewOne() {
        let diagram = SequenceDiagram.preview
        let rows = diagram.rows
        // JSONEncoder (removed) only before, the three new messages only after.
        #expect(rows.before == [0, 1, 2, nil, nil, nil, 3])
        #expect(rows.after == [0, 1, nil, 2, 3, 4, 5])
        #expect(diagram.row(of: 6, at: 0, rows: rows) == 3)
        #expect(diagram.row(of: 6, at: 1, rows: rows) == 5)
        #expect(diagram.row(of: 6, at: 0.5, rows: rows) == 4)
        // A message only on one side stays where it is there; both at once: every message its own row.
        #expect(diagram.row(of: 3, at: 0.3, rows: rows) == 2)
        #expect(diagram.row(of: 6, at: nil, rows: rows) == 6)
        #expect(diagram.rowCount(at: 0, rows: rows) == 4)
        #expect(diagram.rowCount(at: 1, rows: rows) == 6)
        #expect(diagram.rowCount(at: nil, rows: rows) == 7)
    }

    @Test func markdownDrawsSequencesAndInterfacesInMermaid() {
        let text = AIReviewClipboard.visuals(.preview)
        #expect(text.contains("### Logic: Export an invoice"))
        #expect(text.contains("```mermaid\nsequenceDiagram"))
        #expect(text.contains("participant p2 as ExportFormat (added)"))
        #expect(text.contains("  rect rgba(216, 67, 94, 0.18)\n    p1->>p3: ✗ JSONEncoder().encode\n  end"))
        #expect(text.contains("p2-->>p1: encoder"))
        #expect(text.contains("### Interface: Export encoders"))
        #expect(text.contains(#"n2(("InvoiceExporting")):::changed"#))
        #expect(text.contains("n4 --o n2"))
    }

    @Test func visualsSavedBeforeSequencesStillLoad() throws {
        let json = #"{"flows":[],"moves":[],"contracts":[]}"#
        let visuals = try JSONDecoder().decode(ChangeVisuals.self, from: Data(json.utf8))
        #expect(visuals.sequences.isEmpty)
        #expect(visuals.isEmpty)
    }
}
