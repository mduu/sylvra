import Foundation
import Testing

@testable import FeatureAIReview

/// The bar a change must meet before its rating is posted for the human reviewers.
struct PostReadinessTests {
    private func result(
        _ overall: Mergeability?, slop: SlopLevel = .none, findings: [FindingSeverity] = [], risk: RiskLevel = .high
    ) -> ReviewResult {
        var result = ReviewResult(
            summary: "s",
            findings: findings.map { severity in
                ReviewFinding(
                    path: "a.swift", startLine: 1, endLine: 1, severity: severity, category: "bug", title: "t",
                    rationale: "r", suggestion: nil, confidence: 0.9, sources: [])
            }, risk: RiskAssessment(level: risk))
        result.mergeability = overall.map { MergeabilityAssessment(level: $0) }
        result.slop = SlopAssessment(level: slop)
        return result
    }

    @Test func strictAsksForGoodWithoutSlopOrSevereFindingsAndIgnoresRisk() {
        #expect(PostReadiness(result(.good, findings: [.minor, .nit]), bar: .strict).isReady)
        let below = PostReadiness(
            result(.acceptable, slop: .some, findings: [.major, .major, .critical]), bar: .strict)
        #expect(
            below.gaps == [
                "overall acceptable (needs good or better)", "slop some (needs none)", "1 critical finding",
                "2 major findings",
            ])
        #expect(below.line.hasPrefix("Not ready yet (strict bar): overall acceptable"))
        #expect(PostReadiness(result(nil), bar: .lenient).gaps == ["no overall rating"])
    }

    @Test func theBarsGrowStricter() {
        let some = result(.good, slop: .some, findings: [.minor])
        #expect(PostReadiness(some, bar: .lenient).isReady)
        #expect(PostReadiness(some, bar: .standard).isReady)
        #expect(!PostReadiness(some, bar: .strict).isReady)
        #expect(!PostReadiness(result(.good), bar: .veryStrict).isReady)
        #expect(PostReadiness(result(.excellent, findings: [.nit]), bar: .veryStrict).isReady)
        #expect(
            ReadinessBar.strict.requirements
                == "Overall good or better, slop none, no open critical, major findings, nor minor ones with high impact"
        )
    }

    @Test func settledFindingsDontCount() {
        let blocked = result(.good, findings: [.major])
        let settled = Set(blocked.findings.map(\.id))
        #expect(PostReadiness(blocked, bar: .strict, settled: settled).isReady)
    }

    @Test func theSavedBarIsStrictUntilChosen() throws {
        let defaults = try #require(UserDefaults(suiteName: "bar-\(UUID().uuidString)"))
        #expect(ReadinessBar.saved(in: defaults) == .strict)
        defaults.set("very-strict", forKey: ReadinessBar.key)
        #expect(ReadinessBar.saved(in: defaults) == .veryStrict)
    }

    private func minor(_ impact: RiskLevel?, _ likelihood: RiskLevel?, title: String = "t") -> ReviewFinding {
        ReviewFinding(
            path: "a.swift", startLine: 1, endLine: 1, severity: .minor, category: "bug", title: title,
            rationale: "r", impact: impact, likelihood: likelihood)
    }

    @Test func aMinorWithHighImpactCountsForTheStrictBar() {
        #expect(minor(.high, .medium).isImportantMinor)
        #expect(minor(.medium, .high).isImportantMinor)
        #expect(!minor(.high, .low).isImportantMinor)
        #expect(!minor(.medium, .medium).isImportantMinor)
        #expect(!minor(nil, nil).isImportantMinor)
        var result = result(.good)
        result.findings = [minor(.high, .high), minor(.medium, .medium)]
        #expect(PostReadiness(result, bar: .strict).gaps == ["1 minor finding with high impact"])
        #expect(PostReadiness(result, bar: .standard).isReady)
    }

    @Test func importantMinorsAreListedRightAfterTheMajors() {
        let major = ReviewFinding(
            path: "z.swift", startLine: 1, endLine: 1, severity: .major, category: "bug", title: "major",
            rationale: "r")
        let findings = [minor(.low, .low, title: "plain"), minor(.high, .high, title: "important"), major]
        #expect(findings.sorted(by: ReviewFinding.listOrder).map(\.title) == ["major", "important", "plain"])
    }
}
