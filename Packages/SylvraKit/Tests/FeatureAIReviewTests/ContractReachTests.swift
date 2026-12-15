import Foundation
import Testing

@testable import FeatureAIReview

/// Which changed contracts other systems rely on, and breaking those as a finding.
struct ContractReachTests {
    private let opus = AgentSource(provider: "Claude Code", model: "opus", effort: "high")
    private let fable = AgentSource(provider: "Claude Code", model: "fable", effort: "high")
    private let file = ReviewableFile(
        path: "api/Invoices.swift", patch: "@@ -1 +1 @@\n+x", changedNewLines: Set(1...5),
        visibleNewLines: Set(1...40), isNoise: false)

    private func output(_ contracts: String, findings: String = "[]") throws -> AgentReviewOutput {
        let json = #"{"summary":"s","findings":\#(findings),"patterns":[],"visuals":{"contracts":\#(contracts)}}"#
        return try JSONDecoder().decode(AgentReviewOutput.self, from: Data(json.utf8))
    }

    private func contract(_ name: String, reach: String?, breaking: Bool, line: Int = 3) -> String {
        let reach = reach.map { #""reach":"\#($0)","reachReason":"r","# } ?? ""
        return #"{"name":"\#(name)","kind":"endpoint","summary":"s","breaking":\#(breaking),\#(reach)"#
            + #""path":"api/Invoices.swift","line":\#(line),"#
            + #""members":[{"name":"total","change":"removed","breaking":\#(breaking)}]}"#
    }

    @Test func externalContractsComeFirstAndAnUnknownReachCountsAsExternal() throws {
        let agent = try output(
            "[" + contract("Helper", reach: "internal", breaking: true) + ","
                + contract("Legacy", reach: nil, breaking: false) + ","
                + contract("GET /invoices", reach: "external", breaking: true) + "]")
        let visuals = try #require(ReviewMerger.merge([(agent, opus)], files: [file]).visuals)
        #expect(visuals.contracts.map(\.name) == ["GET /invoices", "Legacy", "Helper"])
        #expect(visuals.contracts.map(\.isExternal) == [true, true, false])
    }

    @Test func agentsThatDisagreeMakeItExternal() throws {
        let first = try output("[" + contract("Events", reach: "internal", breaking: false) + "]")
        let second = try output("[" + contract("events", reach: "external", breaking: false) + "]")
        let visuals = try #require(ReviewMerger.merge([(first, opus), (second, fable)], files: [file]).visuals)
        #expect(visuals.contracts.map(\.reach) == [.external])
    }

    @Test func theTeamsPublishedPathsMakeAContractExternal() throws {
        let agent = try output("[" + contract("Invoices", reach: "internal", breaking: false) + "]")
        let visuals = try #require(
            ReviewMerger.merge([(agent, opus)], files: [file], published: ["api/**"]).visuals)
        #expect(visuals.contracts.map(\.reach) == [.external])
        #expect(TeamSettings.parse("published:\n  - api/**\n").published == ["api/**"])
    }

    @Test func teamSettingsCachedBeforePublishedStillLoad() throws {
        let json = #"{"hints":["h"],"ignore":[],"focus":["Billing/**"],"problems":[]}"#
        let settings = try JSONDecoder().decode(TeamSettings.self, from: Data(json.utf8))
        #expect(settings.focus == ["Billing/**"])
        #expect(settings.published.isEmpty)
    }

    @Test func breakingAnExternalContractWithoutAFindingBecomesAMajorFinding() {
        let external = ContractChange(
            name: "GET /invoices", kind: .endpoint, summary: "Drops `total`.", consumers: ["Accounting"],
            members: [.init(name: "total", change: .removed, isBreaking: true)],
            location: CodeLocationText(path: "api/Invoices.swift", startLine: 30, endLine: 30), reach: .external)
        let internalBreak = ContractChange(
            name: "Helper", kind: .interface, members: [.init(name: "f", change: .removed, isBreaking: true)],
            location: CodeLocationText(path: "lib/Helper.swift", startLine: 1, endLine: 1), reach: .internal)
        let findings = ReviewMerger.flaggingBrokenContracts([], contracts: [external, internalBreak], files: [file])
        #expect(findings.count == 1)
        #expect(findings.first?.severity == .major)
        #expect(findings.first?.path == "api/Invoices.swift")
        #expect(findings.first?.title.contains("GET /invoices") == true)
        #expect(findings.first?.rationale.contains("Accounting") == true)
        #expect(findings.first?.suggestion == nil)
        // Line 30 is shown by the diff: anchored there.
        #expect(findings.first?.isAnchored == true)
    }

    @Test func aFindingAboutTheBrokenContractIsRaisedToMajorButNeverLowered() {
        let contract = ContractChange(
            name: "InvoiceDTO", kind: .schema,
            location: CodeLocationText(path: "api/Invoices.swift", startLine: 30, endLine: 30), isBreaking: true,
            reach: .external)
        let minor = ReviewFinding(
            path: "api/Invoices.swift", startLine: 28, endLine: 31, severity: .minor, category: "design",
            title: "Removed field", rationale: "r")
        let critical = ReviewFinding(
            path: "api/Invoices.swift", startLine: 90, endLine: 90, severity: .critical, category: "bug",
            title: "InvoiceDTO loses data", rationale: "r")
        let nit = ReviewFinding(
            path: "api/Invoices.swift", startLine: 30, endLine: 30, severity: .nit, category: "style",
            title: "Comment restates the code", rationale: "r")
        func flagged(_ findings: [ReviewFinding], dismissed: [ReviewFinding] = []) -> [FindingSeverity] {
            ReviewMerger.flaggingBrokenContracts(findings, contracts: [contract], files: [file], dismissed: dismissed)
                .map(\.severity)
        }
        #expect(flagged([minor]) == [.major])
        #expect(flagged([critical]) == [.critical])
        // A nit next to the contract stays a nit; the contract gets its own finding.
        #expect(flagged([nit]) == [.nit, .major])
        // A nit naming the contract is still a nit.
        let namingNit = ReviewFinding(
            path: "api/Invoices.swift", startLine: 2, endLine: 2, severity: .nit, category: "style",
            title: "Comment on InvoiceDTO restates the code", rationale: "r")
        #expect(flagged([namingNit]) == [.nit, .major])
        // Dismissed in an earlier round: not brought back — but only by a finding naming it.
        #expect(flagged([], dismissed: [critical]).isEmpty)
        #expect(flagged([], dismissed: [minor]) == [.major])
    }

    @Test func theAddedFindingIsAnchoredLikeTheAgentsFindings() {
        func added(atLine line: Int, path: String = "api/Invoices.swift") -> ReviewFinding? {
            let contract = ContractChange(
                name: "Events", kind: .event, location: CodeLocationText(path: path, startLine: line, endLine: line),
                isBreaking: true, reach: .external)
            return ReviewMerger.flaggingBrokenContracts([], contracts: [contract], files: [file]).first
        }
        // Lines 1–40 are shown: 44 moves to 40, 60 stays unanchored.
        #expect(added(atLine: 44).map { ($0.startLine, $0.isAnchored) } ?? (0, false) == (40, true))
        #expect(added(atLine: 60)?.isAnchored == false)
        // Without a place: left to the agents.
        let placeless = ContractChange(name: "Events", kind: .event, isBreaking: true, reach: .external)
        #expect(ReviewMerger.flaggingBrokenContracts([], contracts: [placeless], files: [file]).isEmpty)
    }
}
