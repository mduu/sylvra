import Foundation
import SylvraCore
import Testing

@testable import FeatureAIReview

/// A later review round knows the previous one: it is told what not to repeat, and its small points on code that
/// hasn't changed since are shown collapsed.
struct PreviousRoundTests {
    private static func finding(
        _ path: String, _ lines: ClosedRange<Int>, _ severity: FindingSeverity, _ title: String = "Title"
    ) -> ReviewFinding {
        ReviewFinding(
            path: path, startLine: lines.lowerBound, endLine: lines.upperBound, severity: severity, category: "bug",
            title: title, rationale: "")
    }

    @Test func compressesLinesToRanges() {
        #expect(PreviousRound.ranges([3, 4, 5, 9, 12, 13, 14]) == "3–5, 9, 12–14")
        #expect(PreviousRound.ranges([]) == "")
    }

    @Test func marksFindingsOnUnchangedCodeAndNumbersTheRound() {
        let round = PreviousRound(number: 2, items: [], changedLines: ["A.swift": [10, 11]])
        let result = ReviewResult(findings: [
            Self.finding("A.swift", 9...10, .nit),  // touches a changed line
            Self.finding("A.swift", 20...22, .nit),  // same file, unchanged lines
            Self.finding("B.swift", 1...1, .major),  // file unchanged since
        ])
        let marked = round.marking(result)
        #expect(marked.round == 3)
        #expect(marked.findings.map(\.isOnUnchangedCode) == [false, true, true])
        // Only small points on unchanged code are late small finds; a major one stays on the list.
        #expect(marked.findings.map(\.isLateSmallFind) == [false, true, false])
    }

    @Test func theSameVersionAgainIsASecondLookNotANewRound() throws {
        let items = [PreviousRound.Item(finding: Self.finding("A.swift", 1...1, .major), status: nil)]
        let again = try #require(
            PreviousRound(number: 1, items: items, changedLines: nil, isSameVersion: true)
                .promptSection(for: ["A.swift"]))
        #expect(again.contains("the author hasn't changed anything since"))
        #expect(again.contains("never write that something is still, again or remains a problem"))
        #expect(!again.contains("An earlier version"))
        let later = try #require(
            PreviousRound(number: 1, items: items, changedLines: ["A.swift": [1]]).promptSection(for: ["A.swift"]))
        #expect(later.contains("An earlier version of this pull request was reviewed before"))
    }

    @Test func unknownChangesMarkNothing() {
        let round = PreviousRound(number: 1, items: [], changedLines: nil)
        let marked = round.marking(ReviewResult(findings: [Self.finding("A.swift", 1...1, .nit)]))
        #expect(marked.findings.first?.isOnUnchangedCode == nil)
        #expect(marked.findings.first?.isLateSmallFind == false)
    }

    @Test func tellsTheShardWhatWasHandledAndWhatChanged() throws {
        let round = PreviousRound(
            number: 1,
            items: [
                .init(finding: Self.finding("A.swift", 4...4, .minor, "Name is misleading"), status: .dismissed),
                .init(finding: Self.finding("A.swift", 8...9, .major, "Race on cache"), status: .done),
                .init(finding: Self.finding("A.swift", 12...12, .nit, "Typo"), status: nil),
                .init(finding: Self.finding("Other.swift", 1...1, .major, "Not in this shard"), status: nil),
            ],
            changedLines: ["A.swift": [8, 9, 10]])
        let section = try #require(round.promptSection(for: ["A.swift", "B.swift"]))
        #expect(section.contains("[dismissed] A.swift:4–4 (minor, bug): Name is misleading"))
        #expect(section.contains("[done] A.swift:8–9 (major, bug): Race on cache"))
        #expect(section.contains("[open] A.swift:12–12 (nit, bug): Typo"))
        #expect(!section.contains("Not in this shard"))
        #expect(section.contains("- A.swift: 8–10"))
        #expect(section.contains("- B.swift: unchanged"))
        #expect(section.contains("only with severity `major` or `critical`"))
    }

    @Test func withoutKnownChangesThereIsNoHigherBar() throws {
        let round = PreviousRound(
            number: 1, items: [.init(finding: Self.finding("A.swift", 1...1, .nit), status: .done)],
            changedLines: nil)
        let section = try #require(round.promptSection(for: ["A.swift"]))
        #expect(!section.contains("only with severity"))
        #expect(!section.contains("Lines changed since"))
        // Nothing to say about a shard the previous round didn't touch, with unknown changes.
        #expect(round.promptSection(for: ["B.swift"]) == nil)
    }

    @Test func aFindingReportedAgainIsNeverALateFind() {
        let open = Self.finding("A.swift", 20...20, .minor, "Name is misleading")
        let round = PreviousRound(number: 1, items: [.init(finding: open, status: nil)], changedLines: [:])
        let marked = round.marking(
            ReviewResult(findings: [
                Self.finding("A.swift", 22...22, .minor, "Name is misleading"),  // moved, same title
                Self.finding("A.swift", 40...40, .nit, "Something new"),
            ]))
        #expect(marked.findings.map(\.isLateSmallFind) == [false, true])
    }

    @Test func overTheLimitHandledFindingsComeFirst() throws {
        let open = (1...PreviousRound.maxItems).map {
            PreviousRound.Item(finding: Self.finding("A.swift", $0...$0, .nit, "Open \($0)"), status: nil)
        }
        let dismissed = PreviousRound.Item(
            finding: Self.finding("A.swift", 99...99, .minor, "Dismissed one"), status: .dismissed)
        let round = PreviousRound(number: 1, items: open + [dismissed], changedLines: nil)
        let section = try #require(round.promptSection(for: ["A.swift"]))
        #expect(section.contains("Dismissed one"))
        #expect(!section.contains(": Open \(PreviousRound.maxItems)\n"))
        #expect(section.contains("match by title"))
    }
}

struct TouchedLinesTests {
    @Test func countsAddedLinesAndTheLinesAroundDeletions() {
        let patch = """
            @@ -10,5 +10,4 @@ func total()
             let a = 1
            -guard a > 0 else { return }
             let b = 2
            +let c = 3
             return a
            """
        let file = ReviewableFile(
            path: "A.swift", patch: patch, changedNewLines: [12], visibleNewLines: [], isNoise: false)
        // 10: a, (deleted guard between 10 and 11), 11: b, 12: c (added), 13: return.
        #expect(PreviousRound.touchedLines(file) == [10, 11, 12])
    }
}

/// The model passes the previous round on and shows its late small finds collapsed.
@MainActor
struct ReviewRoundModelTests {
    private let id = PullRequestID(owner: "acme", repository: "billing", number: 1234)
    private nonisolated static let path = "Sources/Billing/InvoiceService.swift"

    /// Answers each review with the next of the given findings and records the prompts.
    private final class ScriptedProvider: AgentProvider, @unchecked Sendable {
        let name = "Claude Code"
        private let lock = NSLock()
        private var rounds: [[String]]
        private var recorded: [String] = []
        var prompts: [String] { lock.withLock { recorded } }

        /// - Parameter rounds: per review, its findings as `"line|severity|category|title"`.
        init(_ rounds: [[String]]) { self.rounds = rounds }

        func detectVersion() async -> String? { nil }
        func chat(_ request: ChatRequest) async throws -> ChatReply { ChatReply(text: "", sessionID: "") }
        func review(_ request: ReviewRequest) async throws -> AgentReviewOutput {
            let findings = lock.withLock {
                recorded.append(request.prompt)
                return rounds.isEmpty ? [] : rounds.removeFirst()
            }
            if findings == ["fail"] { throw CancellationError() }
            let json = findings.map { spec in
                let parts = spec.split(separator: "|").map(String.init)
                return """
                    {"path": "\(ReviewRoundModelTests.path)", "startLine": \(parts[0]), "endLine": \(parts[0]), \
                    "severity": "\(parts[1])", "category": "\(parts[2])", "title": "\(parts[3])"}
                    """
            }
            let output = """
                {"summary": "s", "mergeability": {"level": "good", "reasons": []}, \
                "findings": [\(json.joined(separator: ","))]}
                """
            return try JSONDecoder().decode(AgentReviewOutput.self, from: Data(output.utf8))
        }
    }

    private func model(
        _ provider: ScriptedProvider, changedSince: Set<Int> = [9]
    ) -> AIReviewModel {
        let file = ReviewableFile(
            path: Self.path, patch: "@@ -1 +1 @@\n+x", changedNewLines: Set(1...40), visibleNewLines: Set(1...40),
            isNoise: false)
        return AIReviewModel(
            engine: ReviewEngine(provider: provider), files: { _ in [file] }, workspace: { _ in nil },
            changes: { _, _, _ in
                [
                    ReviewableFile(
                        path: Self.path, patch: "", changedNewLines: changedSince, visibleNewLines: changedSince,
                        isNoise: false)
                ]
            },
            defaults: UserDefaults(suiteName: "sylvra-round-\(UUID().uuidString)") ?? .standard)
    }

    @Test func aSecondRoundKnowsTheFirstAndCollapsesOnlyLateSmallFinds() async throws {
        let provider = ScriptedProvider([
            ["9|major|bug|Rounding per line", "20|minor|style|Name is misleading"],
            [
                "9|major|bug|Rounding per line",  // changed line
                "20|minor|style|Name is misleading",  // still open, reported again
                "30|nit|style|Late nit",  // new, on unchanged code
            ],
        ])
        let model = model(provider)
        var head = "first"
        model.currentHeadSHA = { _ in head }
        await model.run(id, title: "Add invoice export", body: "")
        let first = try #require(model.results[id])
        #expect(first.round == nil)
        #expect(!(provider.prompts.first ?? "").contains("Previous review round"))
        model.dismiss(try #require(first.findings.first { $0.severity == .major }))

        head = "second"
        await model.run(id, title: "Add invoice export", body: "")
        let second = try #require(model.results[id])
        #expect(second.round == 2)
        let prompt = try #require(provider.prompts.last)
        #expect(prompt.contains("[dismissed] \(Self.path):9–9"))
        #expect(prompt.contains("[open] \(Self.path):20–20"))
        #expect(prompt.contains("only with severity"))
        #expect(model.quietFindings(for: id).map(\.title) == ["Late nit"])
        #expect(model.visibleFindings(for: id).map(\.title) == ["Rounding per line", "Name is misleading"])
        #expect(model.findingProgress(for: id).total == 2)
    }

    /// Settled points stay settled, and late small finds stay collapsed, however many rounds follow.
    @Test func aThirdRoundStillKnowsWhatTheFirstSettled() async throws {
        let provider = ScriptedProvider([
            ["9|major|bug|Rounding per line"],
            ["30|nit|style|Late nit"],  // rounding no longer reported: dismissed
            ["30|nit|style|Late nit"],  // still open, asked for again
        ])
        let model = model(provider)
        var head = "first"
        model.currentHeadSHA = { _ in head }
        await model.run(id, title: "t", body: "")
        model.dismiss(try #require(model.results[id]?.findings.first))
        head = "second"
        await model.run(id, title: "t", body: "")
        #expect(model.quietFindings(for: id).map(\.title) == ["Late nit"])
        head = "third"
        await model.run(id, title: "t", body: "")
        #expect(model.results[id]?.round == 3)
        #expect((provider.prompts.last ?? "").contains("[dismissed] \(Self.path):9–9"))
        #expect(model.quietFindings(for: id).map(\.title) == ["Late nit"])
    }

    /// Files a failed agent never reviewed aren't "unchanged since the review".
    @Test func afterAnIncompleteRoundThereIsNoHigherBar() async throws {
        let provider = ScriptedProvider([["fail"], ["30|nit|style|Nit"]])
        let model = model(provider)
        var head = "first"
        model.currentHeadSHA = { _ in head }
        await model.run(id, title: "t", body: "")
        #expect(model.results[id]?.isIncomplete == true)
        head = "second"
        await model.run(id, title: "t", body: "")
        #expect(!(provider.prompts.last ?? "").contains("only with severity"))
        #expect(model.quietFindings(for: id).isEmpty)
    }

    /// Running again on the same commit (another model, more effort) is a deliberate second look.
    @Test func runningAgainOnTheSameCommitKeepsTheUsualBar() async throws {
        let provider = ScriptedProvider([["20|minor|style|Name"], ["30|nit|style|Late nit"]])
        let model = model(provider)
        model.currentHeadSHA = { _ in "same" }
        await model.run(id, title: "t", body: "")
        await model.run(id, title: "t", body: "")
        #expect(model.results[id]?.round == 2)
        #expect(!(provider.prompts.last ?? "").contains("only with severity"))
        #expect(model.quietFindings(for: id).isEmpty)
    }

    @Test func readyToMergeOnceNoMajorFindingIsLeft() throws {
        let model = model(ScriptedProvider([]))
        let major = ReviewFinding(
            path: "A.swift", startLine: 1, endLine: 1, severity: .major, category: "bug", title: "Bug", rationale: "")
        let nit = ReviewFinding(
            path: "A.swift", startLine: 2, endLine: 2, severity: .nit, category: "style", title: "Nit", rationale: "")
        var result = ReviewResult(findings: [major, nit])
        result.mergeability = MergeabilityAssessment(level: .good, reasons: [])
        model.restoreForTesting(result, for: id)
        #expect(!model.isReadyToMerge(id))
        model.markDone(major)
        #expect(model.isReadyToMerge(id))
        // Not when agents failed: files may not have been reviewed.
        result.isIncomplete = true
        model.restoreForTesting(result, for: id)
        #expect(!model.isReadyToMerge(id))
        result.isIncomplete = false
        result.mergeability = MergeabilityAssessment(level: .acceptable, reasons: [])
        model.restoreForTesting(result, for: id)
        #expect(!model.isReadyToMerge(id))
    }
}
