import Foundation
import Testing

@testable import FeatureFollowUps

struct PromptTests {
    private let evidence = DemoFollowUps.evidence
    private let inventory = DemoFollowUps.inventory

    private func decode(_ items: String, inventory: RepoInventory? = nil) throws -> [FollowUp] {
        try FollowUpPrompt.decode(
            Data("{\"followUps\":[\(items)]}".utf8), evidence: evidence, inventory: inventory ?? self.inventory)
    }

    @Test func thePromptNumbersTheReviewsPointsAndCarriesInventoryAndMemory() {
        var memory = FollowUpMemory()
        memory.setState(.dismissed, for: DemoFollowUps.followUps[0])
        var settings = FollowUpSettings()
        settings.agentsFileBudget = 200
        let prompt = FollowUpPrompt.prompt(evidence: evidence, inventory: inventory, settings: settings, memory: memory)
        #expect(prompt.contains("Reviewed change: acme/billing#1234 — Add invoice export"))
        #expect(
            prompt.contains(
                "E1 [finding, major] Rounding per line item changes invoice totals (Sources/Billing/InvoiceService.swift:9)"
            ))
        #expect(prompt.contains("E4 [pattern] Single rounding point"))
        #expect(prompt.contains("E5 [wholeChange] Export formats are defined in two places"))
        #expect(prompt.contains("- Lint and type-check configuration: .swiftlint.yml"))
        #expect(
            prompt.contains(
                "- key `ci-run-tests`: Run the tests on every pull request (dismissed by the user: do not suggest again)"
            ))
        #expect(prompt.contains("about 200 lines"))
        #expect(prompt.contains("Prefer a deterministic tool over a rule in prose"))
        // Cursor and Gemini are not this repository's agents unless its settings say so.
        #expect(!prompt.contains("Cursor"))
    }

    @Test func aValidAnswerBecomesAFollowUpWithItsEvidence() throws {
        let followUps = try decode(
            """
            {"key":"SwiftLint force_unwrapping","priority":"gate","title":" Make force unwraps a lint error ",
             "rationale":"Crashes.","change":"Enable the rule.","tool":"SwiftLint","files":["./.swiftlint.yml"],
             "complexity":"low","evidence":[2,2,1]}
            """)
        let followUp = try #require(followUps.first)
        #expect(followUp.id == "tooling:swiftlint-force-unwrapping")
        #expect(followUp.title == "Make force unwraps a lint error")
        #expect(followUp.files == [".swiftlint.yml"])
        #expect(
            followUp.evidence.map(\.title) == [
                "CSV values are not escaped", "Rounding per line item changes invoice totals",
            ])
        #expect(followUp.kind == .tooling)
    }

    @Test func whatDoesNotHoldUpIsDropped() throws {
        // No evidence among the review's points, an unknown priority, no title, no usable key.
        #expect(try decode(#"{"key":"a","priority":"gate","title":"A","files":[],"evidence":[]}"#).isEmpty)
        #expect(try decode(#"{"key":"a","priority":"gate","title":"A","files":[],"evidence":[0,99]}"#).isEmpty)
        #expect(try decode(#"{"key":"a","priority":"urgent","title":"A","files":[],"evidence":[1]}"#).isEmpty)
        #expect(try decode(#"{"key":"a","priority":"gate","title":"  ","files":[],"evidence":[1]}"#).isEmpty)
        #expect(try decode(#"{"key":"--","priority":"gate","title":"A","files":[],"evidence":[1]}"#).isEmpty)
        // A foundation although the repository has an agent configuration.
        #expect(try decode(#"{"key":"a","priority":"foundation","title":"A","files":[],"evidence":[1]}"#).isEmpty)
        // Without agent configuration a foundation needs no finding.
        var scanned = RepoInventory()
        scanned.isScanned = true
        let foundation = #"{"key":"a","priority":"foundation","title":"A","files":[],"evidence":[]}"#
        #expect(try decode(foundation, inventory: scanned).count == 1)
        // A repository that could not be scanned is not known to lack one.
        #expect(try decode(foundation, inventory: RepoInventory()).isEmpty)
    }

    @Test func pathsOutsideTheRepositoryAreRemoved() throws {
        let followUps = try decode(
            #"{"key":"a","priority":"context","title":"A","files":["/etc/passwd","../x","~/y","specs/a.md",""],"evidence":[1]}"#
        )
        #expect(followUps.first?.files == ["specs/a.md"])
        #expect(FollowUpPrompt.safePath("a/../../b") == nil)
    }

    @Test func anAnswerThatIsNotTheSchemaThrows() {
        #expect(throws: (any Error).self) {
            try FollowUpPrompt.decode(Data("{\"nope\":1}".utf8), evidence: evidence, inventory: inventory)
        }
    }
}

struct TextTests {
    private let followUp = DemoFollowUps.followUps[0]

    @Test func thePromptForAnAgentSaysWhatWhyAndWhere() {
        let text = FollowUpText.prompt(for: followUp, repository: "acme/billing")
        #expect(text.hasPrefix("Improve the repository acme/billing"))
        #expect(text.contains("### Run the tests on every pull request"))
        #expect(text.contains("**Gate · GitHub Actions** · complexity low"))
        #expect(
            text.contains(
                "- MINOR · No test for rounding of many small items (Tests/BillingTests/InvoiceServiceTests.swift:16)"))
        #expect(text.contains("- REPOSITORY · pr.yml has no test step"))
        #expect(text.contains("- `.github/workflows/pr.yml`"))
    }

    @Test func issueAndPullRequestCarryTheEvidenceAndWhereTheyComeFrom() {
        let issue = FollowUpText.issue(for: followUp, reviewedChange: "acme/billing#1234 — Add invoice export")
        #expect(issue.title == followUp.title)
        #expect(issue.body.contains("## Why") && issue.body.contains("## Evidence") && issue.body.contains("## What"))
        #expect(
            issue.body.hasSuffix("_Suggested by an AI review of acme/billing#1234 — Add invoice export in Sylvra._"))
        let pullRequest = FollowUpText.pullRequest(for: followUp, reviewedChange: "acme/billing#1234")
        #expect(pullRequest.body.contains("Follow-up from the AI review of acme/billing#1234"))
        // No attribution without a reviewed change.
        #expect(!FollowUpText.issue(for: followUp, reviewedChange: nil).body.contains("Sylvra"))
    }

    @Test func theSessionPromptKeepsTheAgentFromCommittingAndBuildsOrExplores() {
        let build = FollowUpText.sessionPrompt(for: followUp, repository: "acme/billing", mode: .build)
        #expect(build.contains("fresh worktree of acme/billing on its default branch"))
        #expect(build.contains("Do not commit, push or open a pull request"))
        #expect(build.contains("Make this change now."))
        let explore = FollowUpText.sessionPrompt(for: followUp, repository: "acme/billing", mode: .explore)
        #expect(explore.contains("Do not change anything yet."))
        #expect(FollowUpText.chatQuestion(for: followUp).contains("Which other ways are there"))
    }

    @Test func labelsAndTheMarkdownSection() {
        #expect(FollowUpText.label(for: DemoFollowUps.followUps[2]) == "Prose → gate · SwiftLint")
        #expect(FollowUpText.label(for: DemoFollowUps.followUps[3]) == "Context")
        #expect(FollowUpText.markdown([]).isEmpty)
        let section = FollowUpText.markdown(Array(DemoFollowUps.followUps.prefix(2)))
        #expect(section.hasPrefix("## Follow-ups for the repository"))
        #expect(section.components(separatedBy: "\n### ").count == 3)
    }
}

struct MemoryTests {
    private let followUp = DemoFollowUps.followUps[0]

    @Test func everyChangeCountsOnceAndTheStateSurvivesNewReviews() {
        var memory = FollowUpMemory()
        memory.note([followUp], change: "acme/billing#1")
        memory.note([followUp], change: "acme/billing#1")
        memory.note([followUp], change: "acme/billing#2")
        #expect(memory.seenCount(followUp.id) == 2)
        memory.setState(.dismissed, for: followUp)
        memory.note([followUp], change: "acme/billing#3")
        #expect(memory.state(of: followUp.id) == .dismissed)
        #expect(memory.seenCount(followUp.id) == 3)
        #expect(memory.dismissed == [followUp.id])
        #expect(memory.state(of: "unknown") == .proposed)
    }

    @Test func aMergedPullRequestFinishesTheFollowUpAClosedOneFreesIt() {
        var memory = FollowUpMemory()
        memory.setState(.pullRequest, for: followUp, number: 12, url: URL(string: "https://github.com/a/b/pull/12"))
        memory.resolvePullRequest(of: followUp.id, merged: nil)
        #expect(memory.state(of: followUp.id) == .pullRequest)
        var closed = memory
        closed.resolvePullRequest(of: followUp.id, merged: false)
        #expect(closed.state(of: followUp.id) == .proposed && closed[followUp.id]?.number == nil)
        memory.resolvePullRequest(of: followUp.id, merged: true)
        #expect(memory.state(of: followUp.id) == .merged && memory[followUp.id]?.number == 12)
    }

    @Test func memoryRoundTripsThroughJSON() throws {
        var memory = FollowUpMemory()
        memory.note([followUp], change: "acme/billing#1", now: Date(timeIntervalSince1970: 1_800_000_000))
        memory.setState(.issue, for: followUp, number: 7)
        let data = try JSONEncoder().encode(["acme/billing": memory])
        #expect(try JSONDecoder().decode([String: FollowUpMemory].self, from: data) == ["acme/billing": memory])
    }
}

/// Follow-ups saved by earlier versions (with `effort`) still load, their size read as complexity.
struct FollowUpComplexityTests {
    @Test func readsTheEarlierEffort() throws {
        let json = #"""
            {"id":"tooling:x","priority":"gate","title":"T","rationale":"R","change":"C","files":[],
             "effort":"large","evidence":[]}
            """#
        let followUp = try JSONDecoder().decode(FollowUp.self, from: Data(json.utf8))
        #expect(followUp.complexity == .high)
        let encoded = String(decoding: try JSONEncoder().encode(followUp), as: UTF8.self)
        #expect(encoded.contains(#""complexity":"high""#) && !encoded.contains("effort"))
    }
}
