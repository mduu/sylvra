import FeatureAIReview
import Foundation
import Testing

@testable import LocalReview

/// Fixing and reviewing again: each local review is kept for the next one, which then knows what was settled.
struct LocalRoundTests {
    @Test func findsTheLinesChangedSinceTheRound() {
        let old = "a\nb\nc\nd"
        #expect(LocalRound.changedLines(from: old, to: old).isEmpty)
        // A replaced line also touches the line before it, as the app's rounds do (`PreviousRound.touchedLines`).
        #expect(LocalRound.changedLines(from: old, to: "a\nB\nc\nd") == [1, 2])
        #expect(LocalRound.changedLines(from: old, to: "a\nb\nnew\nc\nd") == [3])
        // A removed line touches the lines around it.
        #expect(LocalRound.changedLines(from: old, to: "a\nc\nd") == [1, 2])
        // A file the round didn't review changed throughout.
        #expect(LocalRound.changedLines(from: nil, to: "x\ny") == [1, 2])
    }

    @Test func passesTheDecisionsOnAsThePreviousRound() {
        let fixed = ReviewFinding(
            path: "a.swift", startLine: 2, endLine: 2, severity: .major, category: "bug", title: "Rounding wrong",
            rationale: "r")
        let kept = ReviewFinding(
            path: "a.swift", startLine: 4, endLine: 4, severity: .major, category: "design", title: "Too generic",
            rationale: "r")
        var result = ReviewResult(summary: "s", findings: [fixed, kept])
        result.round = 2
        let round = LocalRound(result: result, files: ["a.swift": "a\nb\nc\nd"])
        let (previous, unmatched) = round.previous(
            settling: [
                .init(path: "a.swift", title: "rounding WRONG", status: .done),
                .init(path: "a.swift", title: "Too generic", status: .dismissed),
                .init(path: "b.swift", title: "Gone", status: .done),
            ], now: ["a.swift": "a\nB\nc\nd", "new.swift": "x"])
        #expect(previous.number == 2)
        #expect(previous.items.map(\.status) == [.done, .dismissed])
        #expect(previous.changedLines == ["a.swift": [1, 2], "new.swift": [1]])
        #expect(unmatched.map(\.title) == ["Gone"])
        #expect(!previous.isSameVersion)
        // Nothing changed since: reviewing again is a second look.
        #expect(round.previous(settling: [], now: ["a.swift": "a\nb\nc\nd"]).round.isSameVersion)
    }

    @Test func aDismissedFindingReportedAgainDoesntKeepTheChangeBelowTheBar() {
        let kept = ReviewFinding(
            path: "a.swift", startLine: 4, endLine: 4, severity: .major, category: "design", title: "Too generic",
            rationale: "r")
        var result = ReviewResult(summary: "s", findings: [kept])
        result.mergeability = MergeabilityAssessment(level: .good)
        result.slop = SlopAssessment(level: .none)
        #expect(!PostReadiness(result, bar: .strict).isReady)
        result.settledEarlier = [SettledFinding(finding: kept, status: .dismissed)]
        #expect(PostReadiness(result, bar: .strict).isReady)
    }

    @Test func parsesRoundsAndRefusesSettlingWithoutOne() throws {
        let here = URL(fileURLWithPath: "/work/repo", isDirectory: true)
        guard
            case .review(let options) = try LocalReviewCommand.parse(
                ["review", "--round", "r.json", "--settle", "s.json"], currentDirectory: here)
        else {
            Issue.record("expected a review")
            return
        }
        #expect(options.round?.path == "/work/repo/r.json")
        #expect(options.settle?.path == "/work/repo/s.json")
        guard
            case .review(let focused) = try LocalReviewCommand.parse(
                ["review", "--focus", "Billing/**", "--focus=Auth/**", "--hint", "h"], currentDirectory: here)
        else {
            Issue.record("expected a review")
            return
        }
        #expect(focused.focus == ["Billing/**", "Auth/**"])
        #expect(
            LocalReviewRunner.hints(focused) == [
                "h",
                "The author asks for extra care in these paths; review changes there with extra care: "
                    + "Billing/**, Auth/**",
            ])
        #expect(throws: LocalReviewCommand.ParseError.requires(option: "--settle", other: "--round <file>")) {
            try LocalReviewCommand.parse(["review", "--settle", "s.json"], currentDirectory: here)
        }
    }

    @MainActor @Test func theSecondRunKnowsTheFirst() async throws {
        let repository = try await ScratchRepository.make()
        let runner = LocalReviewRunner(
            provider: DemoAgentProvider(delay: .zero), heartbeat: .seconds(60),
            defaults: { ReviewSettings(models: ["opus"], effort: "high", maxParallelAgents: 1) },
            followUpsEnabled: { false }, bar: { .strict })
        let file = repository.root.appending(path: ".sylvra-round.json")
        var options = LocalReviewOptions(directory: repository.root)
        options.base = "main"
        options.round = file
        options.derivesFollowUps = false
        let first = try await runner.run(options) { _ in }
        try #require(first.round).write(to: file)
        #expect(first.round?.files["price.py"]?.contains("- discount") == true)

        let decided = try #require(first.result?.findings.first)
        let settle = repository.root.appending(path: ".sylvra-settle.json")
        try JSONEncoder().encode([
            LocalRound.Decision(path: decided.path, title: decided.title, status: .dismissed)
        ]).write(to: settle)
        options.settle = settle
        var lines: [String] = []
        let second = try await runner.run(options) { lines.append($0) }
        #expect(second.result?.round == 2)
        #expect(lines.contains("Round 2: the reviewers know round 1 (0 done, 1 dismissed)"))
        #expect(second.result?.settledEarlier.map(\.status) == [.dismissed])
        #expect(LocalReviewOutput.markdown(second).contains("Round 2: the reviewers knew round 1"))
    }
}

/// The repository's team settings apply to local reviews.
@MainActor
struct LocalTeamSettingsTests {
    @Test func theTeamsSettingsShapeTheReview() async throws {
        let repository = try await ScratchRepository.make()
        try FileManager.default.createDirectory(
            at: repository.root.appending(path: ".github"), withIntermediateDirectories: true)
        try repository.write(
            ".github/sylvra.yml",
            """
            bar: very-strict
            ignore: [coupon.py]
            hints: [Money is never a float]
            ratingComment:
              mode: off
            language: German
            colour: blue
            """)
        let runner = LocalReviewRunner(
            provider: DemoAgentProvider(delay: .zero), heartbeat: .seconds(60),
            defaults: {
                ReviewSettings(models: ["opus"], effort: "high", maxParallelAgents: 1, agentLanguage: "English")
            },
            followUpsEnabled: { false }, bar: { .standard })
        var options = LocalReviewOptions(directory: repository.root)
        options.base = "main"
        var lines: [String] = []
        let report = try await runner.run(options) { lines.append($0) }
        // coupon.py is ignored; the team's file itself is a new file of the change.
        #expect(report.fileCount == 2)
        #expect(report.settings.agentLanguage == "German")
        #expect(report.bar == .veryStrict && report.isTeamBar)
        #expect(report.readiness?.line.contains("team's very strict bar") == true)
        #expect(report.result?.team?.hints == ["Money is never a float"])
        #expect(LocalReviewOutput.ratingComment(report) == nil)
        #expect(lines.contains(".github/sylvra.yml: colour: unknown setting"))
        let markdown = LocalReviewOutput.markdown(report)
        #expect(markdown.contains("## Team settings (.github/sylvra.yml)\n\n- Bar: at least very strict"))
        #expect(markdown.contains("Couldn't read:\n- colour: unknown setting"))
    }
}
