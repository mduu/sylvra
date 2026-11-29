import Foundation
import Testing

@testable import FeatureFollowUps

struct RankingTests {
    private let major = FollowUpEvidence(
        source: .finding, title: "Force unwrap", location: "A.swift:3", severity: "major")
    private let minor = FollowUpEvidence(source: .finding, title: "Naming", location: "B.swift:1", severity: "minor")
    private let pattern = FollowUpEvidence(source: .pattern, title: "Module boundaries", location: "C.swift:9")

    private func followUp(
        _ key: String, _ priority: FollowUpPriority, evidence: [FollowUpEvidence]
    ) -> FollowUp {
        FollowUp(
            id: FollowUp.fingerprint(kind: priority.kind, key: key), priority: priority, title: key, rationale: "",
            change: "", evidence: evidence)
    }

    private var configured: RepoInventory {
        var inventory = RepoInventory()
        inventory.isScanned = true
        inventory.agentConfigs = ["AGENTS.md"]
        return inventory
    }

    @Test func gatesComeFirstThenFoundationThenProseToGateThenContext() {
        var bare = RepoInventory()
        bare.isScanned = true
        bare.scripts = ["scripts/lint.sh"]
        let ranked = FollowUpRanker.rank(
            [
                followUp("spec", .context, evidence: [major]),
                followUp("boundaries", .proseToGate, evidence: [pattern]),
                followUp("lint", .gate, evidence: [major]),
            ], inventory: bare, memory: FollowUpMemory())
        #expect(ranked.map(\.priority) == [.gate, .foundation, .proseToGate, .context])
    }

    @Test func aRepositoryWithoutAgentConfigAlwaysGetsTheFoundationNamingItsGates() throws {
        var bare = RepoInventory()
        bare.isScanned = true
        bare.missingAgentConfigs = ["AGENTS.md", "CLAUDE.md", ".github/copilot-instructions.md"]
        bare.scripts = ["scripts/lint.sh", "scripts/deploy.sh"]
        bare.ciCommands = ["swift test"]
        // More gates than fit: the foundation still has its place among the five.
        let gates = (1...6).map { followUp("gate-\($0)", .gate, evidence: [major]) }
        let ranked = FollowUpRanker.rank(gates, inventory: bare, memory: FollowUpMemory())
        #expect(ranked.count == 5)
        let foundation = try #require(ranked.first { $0.priority == .foundation })
        #expect(foundation.files == ["AGENTS.md", "CLAUDE.md"])
        #expect(foundation.change.contains("`scripts/lint.sh`"))
        #expect(foundation.change.contains("`swift test`"))
        #expect(!foundation.change.contains("deploy"))
        // Gates still lead.
        #expect(ranked.first?.priority == .gate)

        // With agent configuration there is no foundation follow-up.
        #expect(
            !FollowUpRanker.rank(gates, inventory: configured, memory: FollowUpMemory()).contains {
                $0.priority == .foundation
            })
    }

    @Test func theAgentsOwnFoundationIsKeptAndGetsTheGates() {
        var bare = RepoInventory()
        bare.isScanned = true
        bare.ciCommands = ["npm test"]
        let own = FollowUp(
            id: "agentSetup:agents-md", priority: .foundation, title: "Add AGENTS.md", rationale: "",
            change: "Write it.")
        let ranked = FollowUpRanker.rank([own], inventory: bare, memory: FollowUpMemory())
        #expect(ranked.count == 1)
        #expect(ranked[0].title == "Add AGENTS.md")
        #expect(ranked[0].change.hasPrefix("Write it.") && ranked[0].change.contains("`npm test`"))
    }

    @Test func withoutACheckoutNothingIsKnownSoNoFoundationIsClaimed() {
        // Not scanned is not "has no agent configuration".
        #expect(FollowUpRanker.rank([], inventory: RepoInventory(), memory: FollowUpMemory()).isEmpty)
        #expect(RepoInventory().markdown().contains("could not be scanned"))
    }

    @Test func weakEvidenceFromOneChangeIsHeldBackUntilItShowsUpAgain() {
        let weak = followUp("naming", .gate, evidence: [minor])
        var memory = FollowUpMemory()
        memory.note([weak], change: "acme/billing#1")
        #expect(FollowUpRanker.rank([weak], inventory: configured, memory: memory).isEmpty)
        memory.note([weak], change: "acme/billing#2")
        #expect(FollowUpRanker.rank([weak], inventory: configured, memory: memory).map(\.id) == [weak.id])
    }

    @Test func dismissedAndMergedFollowUpsAreNotOfferedAgainButOpenOnesStayVisible() {
        let lint = followUp("lint", .gate, evidence: [major])
        let tests = followUp("tests", .gate, evidence: [major])
        let hook = followUp("hook", .gate, evidence: [minor])
        var memory = FollowUpMemory()
        memory.setState(.dismissed, for: lint)
        memory.setState(.merged, for: tests)
        memory.setState(.pullRequest, for: hook, number: 12)
        let ranked = FollowUpRanker.rank([lint, tests, hook], inventory: configured, memory: memory)
        #expect(ranked.map(\.id) == [hook.id])
    }

    @Test func sameFollowUpTwiceIsOneWithAllEvidenceAndMoreEvidenceRanksHigher() {
        let ranked = FollowUpRanker.rank(
            [
                followUp("tests", .gate, evidence: [major]), followUp("lint", .gate, evidence: [major]),
                followUp("lint", .gate, evidence: [pattern]),
            ], inventory: configured, memory: FollowUpMemory())
        #expect(ranked.map(\.title) == ["lint", "tests"])
        #expect(ranked[0].evidence == [major, pattern])
    }

    @Test func recurrenceAcrossChangesOutweighsASingleFinding() {
        let lint = followUp("lint", .gate, evidence: [major])
        let tests = followUp("tests", .gate, evidence: [major])
        var memory = FollowUpMemory()
        for change in ["a#1", "a#2", "a#3"] { memory.note([tests], change: change) }
        memory.note([lint], change: "a#3")
        #expect(
            FollowUpRanker.rank([lint, tests], inventory: configured, memory: memory).map(\.title) == ["tests", "lint"])
    }

    @Test func fingerprintsIgnoreWordingOfTheKey() {
        #expect(
            FollowUp.fingerprint(kind: .tooling, key: "SwiftLint: force_unwrapping")
                == FollowUp.fingerprint(kind: .tooling, key: "swiftlint-force-unwrapping"))
        #expect(
            FollowUp.fingerprint(kind: .tooling, key: "lint") != FollowUp.fingerprint(kind: .agentSetup, key: "lint"))
        #expect(followUp("x", .gate, evidence: []).slug == "x")
        let title = FollowUp(
            id: "a", priority: .gate, title: "Make force-unwraps a lint error — für alle!", rationale: "", change: "")
        #expect(title.slug == "make-force-unwraps-a-lint-error")
    }
}
