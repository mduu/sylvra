import Foundation
import SylvraCore
import Testing

@testable import FeatureAIReview

/// The AI's view of what a pull request is about: asked of the drawing agents, checked and merged.
struct ChangeFocusTests {
    private let opus = AgentSource(provider: "Claude Code", model: "opus", effort: "high")
    private let fable = AgentSource(provider: "Claude Code", model: "fable", effort: "high")

    private func file(_ path: String) -> ReviewableFile {
        ReviewableFile(
            path: path, patch: "@@ -1 +1 @@\n+x", changedNewLines: [1], visibleNewLines: [1], isNoise: false)
    }

    private func output(focus: String) throws -> AgentReviewOutput {
        try JSONDecoder().decode(
            AgentReviewOutput.self,
            from: Data(#"{"summary":"s","findings":[],"patterns":[],"focus":\#(focus)}"#.utf8))
    }

    @Test func rolesAreCheckedAndTheFirstPerFileWins() throws {
        let first = try output(
            focus: """
                {"summary":"The core is the export.","files":[\
                {"path":"a.swift","role":"core","reason":"export"},\
                {"path":"b.swift","role":"noise","reason":"rename","noiseLines":[{"startLine":3,"endLine":9},\
                {"startLine":0,"endLine":2},{"startLine":8,"endLine":4}]},\
                {"path":"gone.swift","role":"core","reason":"not in the diff"},\
                {"path":"c.swift","role":"chaff","reason":"unknown role"}]}
                """)
        let second = try output(
            focus: #"{"summary":"Other words.","files":[{"path":"a.swift","role":"noise","reason":"x"},"#
                + #"{"path":"c.swift","role":"supporting","reason":"tests"}]}"#)
        let focus = try #require(
            ReviewMerger.merge(
                [(first, opus), (second, fable)], files: [file("a.swift"), file("b.swift"), file("c.swift")]
            ).focus)
        #expect(focus.summary == "The core is the export.")
        #expect(focus.files.map(\.path) == ["a.swift", "b.swift", "c.swift"])
        #expect(focus.files.map(\.role) == [.core, .noise, .supporting])
        #expect(focus.files[1].noiseLines == [3...9])
    }

    @Test func noFocusIsNil() throws {
        let raw = try output(focus: #"{"summary":"","files":[]}"#)
        #expect(ReviewMerger.merge([(raw, opus)], files: [file("a.swift")]).focus == nil)
    }

    @Test func thePromptAsksForTheFocusOnlyWhenTheAgentDraws() throws {
        var request = ReviewRequest(
            pullRequestTitle: "t", pullRequestBody: "", shard: .init(name: "Core", files: [file("a.swift")]),
            repositoryContext: [], history: [], model: "opus", effort: "high", language: "English",
            workingDirectory: nil)
        #expect(!request.prompt.contains("## Focus"))
        request.drawsVisuals = true
        #expect(request.prompt.contains("## Focus"))
        let schema = try JSONSerialization.jsonObject(with: Data(ReviewRequest.outputSchema.utf8)) as? [String: Any]
        let properties = schema?["properties"] as? [String: Any]
        #expect(properties?["focus"] != nil)
    }

    @Test func resultsRoundTripAndOlderOnesDecodeWithoutAFocus() throws {
        var result = ReviewResult(summary: "s")
        result.focus = ChangeFocus(
            summary: "core", files: [.init(path: "a.swift", role: .noise, reason: "r", noiseLines: [1...2])])
        let decoded = try JSONDecoder().decode(ReviewResult.self, from: JSONEncoder().encode(result))
        #expect(decoded.focus == result.focus)
        let old = #"{"summary":"s","findings":[],"patterns":[],"history":[]}"#
        #expect(try JSONDecoder().decode(ReviewResult.self, from: Data(old.utf8)).focus == nil)
    }
}
