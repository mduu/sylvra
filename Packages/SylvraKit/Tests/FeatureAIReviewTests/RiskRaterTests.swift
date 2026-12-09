import Foundation
import Testing

@testable import FeatureAIReview

/// Fable judges risk best: with several models, its ratings count.
struct RiskRaterTests {
    private let opus = AgentSource(provider: "Claude Code", model: "opus", effort: "high")
    private let fable = AgentSource(provider: "Claude Code", model: "fable", effort: "high")
    private let sonnet = AgentSource(provider: "Claude Code", model: "sonnet", effort: "high")

    private let file = ReviewableFile(
        path: "a.swift", patch: "@@ -1 +1 @@\n+x", changedNewLines: Set(1...5), visibleNewLines: Set(1...8),
        isNoise: false)

    private func output(risk: String, impact: String = "low", likelihood: String = "low") throws -> AgentReviewOutput {
        let json = """
            {"summary":"s","risk":{"level":"\(risk)","reasons":["\(risk) reason"]},"patterns":[],\
            "findings":[{"path":"a.swift","startLine":2,"endLine":2,"severity":"major","category":"bug",\
            "title":"Totals are rounded per line","rationale":"r","confidence":0.8,"impact":"\(impact)",\
            "likelihood":"\(likelihood)"}]}
            """
        return try JSONDecoder().decode(AgentReviewOutput.self, from: Data(json.utf8))
    }

    @Test func fablesRiskCountsOverTheOtherModels() throws {
        let result = ReviewMerger.merge(
            [(try output(risk: "high"), opus), (try output(risk: "low"), fable)], files: [file])
        #expect(result.risk?.level == .low)
        #expect(result.risk?.reasons == ["low reason"])
    }

    @Test func withoutFableTheHighestRiskCounts() throws {
        let result = ReviewMerger.merge(
            [(try output(risk: "low"), opus), (try output(risk: "high"), sonnet)], files: [file])
        #expect(result.risk?.level == .high)
    }

    @Test func fablesImpactAndLikelihoodCountForTheSameFinding() throws {
        // Whichever model answered first.
        for order in [[opus, fable], [fable, opus]] {
            let outputs = try order.map { source in
                source == fable
                    ? (try output(risk: "low", impact: "medium", likelihood: "low"), source)
                    : (try output(risk: "low", impact: "high", likelihood: "high"), source)
            }
            let finding = try #require(ReviewMerger.merge(outputs, files: [file]).findings.first)
            #expect(finding.impact == .medium)
            #expect(finding.likelihood == .low)
            #expect(Set(finding.sources.map(\.model)) == ["opus", "fable"])
        }
    }

    @Test func withoutFableTheHigherRatingCounts() throws {
        let outputs = [
            (try output(risk: "low", impact: "low", likelihood: "high"), opus),
            (try output(risk: "low", impact: "high", likelihood: "low"), sonnet),
        ]
        let finding = try #require(ReviewMerger.merge(outputs, files: [file]).findings.first)
        #expect(finding.impact == .high)
        #expect(finding.likelihood == .high)
    }

    @Test func groupedFindingsKeepFablesRatings() {
        func finding(_ title: String, line: Int, impact: RiskLevel, source: AgentSource) -> ReviewFinding {
            ReviewFinding(
                path: "a.swift", startLine: line, endLine: line, severity: .major, category: "bug", title: title,
                rationale: "r", suggestion: nil, confidence: 0.8, impact: impact, likelihood: impact,
                sources: [source], isAnchored: true)
        }
        let result = ReviewResult(findings: [
            finding("Rounding drifts", line: 2, impact: .high, source: opus),
            finding("Rundung pro Position", line: 9, impact: .low, source: fable),
        ])
        let merged = FindingConsolidator.apply(.init(findings: [[0, 1]]), to: result)
        #expect(merged.findings.count == 1)
        #expect(merged.findings.first?.impact == .low)
    }
}
