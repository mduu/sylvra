import Foundation
import SylvraCore

/// Canned follow-ups for `--demo` and previews (they match the demo review of the AI review slice).
public enum DemoFollowUps {
    public static let evidence = ReviewEvidence(
        change: "acme/billing#1234 — Add invoice export",
        findings: [
            .init(
                title: "Rounding per line item changes invoice totals",
                location: "Sources/Billing/InvoiceService.swift:9", severity: "major"),
            .init(
                title: "CSV values are not escaped", location: "Sources/Export/CSVEncoder.swift:8", severity: "major"),
            .init(
                title: "No test for rounding of many small items",
                location: "Tests/BillingTests/InvoiceServiceTests.swift:16", severity: "minor"),
        ],
        violatedPatterns: [.init(title: "Single rounding point", location: "Sources/Billing/InvoiceService.swift:9")],
        wholeChange: [.init(title: "Export formats are defined in two places")])

    public static let inventory: RepoInventory = {
        var inventory = RepoInventory()
        inventory.isScanned = true
        inventory.agentConfigs = ["AGENTS.md", "CLAUDE.md"]
        inventory.missingAgentConfigs = [".github/copilot-instructions.md"]
        inventory.agentsFileLines = 61
        inventory.documentationFolders = ["specs"]
        inventory.workflows = [".github/workflows/pr.yml"]
        inventory.ciCommands = ["swift build", "swiftlint lint --strict"]
        inventory.lintConfigs = [".swiftlint.yml"]
        inventory.scripts = ["scripts/lint.sh"]
        inventory.testFolders = ["Tests"]
        return inventory
    }()

    public static let followUps: [FollowUp] = [
        FollowUp(
            id: FollowUp.fingerprint(kind: .tooling, key: "ci-run-tests"), priority: .gate,
            title: "Run the tests on every pull request",
            rationale: "The pull request workflow builds but never runs the tests, so the missing rounding test "
                + "and a broken test target only show up in review.",
            change: "Add a step `swift test --parallel` after the build step in `.github/workflows/pr.yml`.",
            tool: "GitHub Actions", files: [".github/workflows/pr.yml"], complexity: .low,
            evidence: [evidence.numbered[2], FollowUpEvidence(source: .repository, title: "pr.yml has no test step")]),
        FollowUp(
            id: FollowUp.fingerprint(kind: .tooling, key: "csv-escaping-test"), priority: .gate,
            title: "Add a round-trip test for every export format",
            rationale: "Unescaped CSV values break imports and allow formula injection; a round-trip test with "
                + "commas, quotes and newlines fails before a reviewer has to notice.",
            change: "Add `ExportFormatTests` with one parameterized round-trip test over `ExportFormat.allCases`.",
            tool: "Swift Testing", files: ["Tests/ExportTests/ExportFormatTests.swift"], complexity: .medium,
            evidence: [evidence.numbered[1]]),
        FollowUp(
            id: FollowUp.fingerprint(kind: .tooling, key: "single-rounding-point"), priority: .proseToGate,
            title: "Check the single rounding point with a lint rule",
            rationale: "specs/billing.md already requires rounding only on the invoice total. The rule was broken "
                + "anyway, so check it instead of restating it.",
            change: "Add a SwiftLint custom rule that flags `.rounded(` in `Sources/Billing` outside "
                + "`InvoiceTotal.swift`.",
            tool: "SwiftLint", files: [".swiftlint.yml"], complexity: .low,
            evidence: [evidence.numbered[3], evidence.numbered[0]]),
        FollowUp(
            id: FollowUp.fingerprint(kind: .agentSetup, key: "export-formats-spec"), priority: .context,
            title: "Describe how to add an export format",
            rationale: "The CSV export touched places the spec doesn't mention; the next format will be scattered "
                + "the same way.",
            change: "Add a section “Export formats” to `specs/architecture.md` (one case of `ExportFormat`, one "
                + "encoder, one round-trip test) and one line with a pointer in AGENTS.md.",
            files: ["specs/architecture.md", "AGENTS.md"], complexity: .medium,
            evidence: [evidence.numbered[4], evidence.numbered[0]]),
    ]

    public static let diff = """
        diff --git a/.github/workflows/pr.yml b/.github/workflows/pr.yml
        --- a/.github/workflows/pr.yml
        +++ b/.github/workflows/pr.yml
        @@ -12,3 +12,5 @@ jobs:
               - uses: actions/checkout@v4
               - name: Build
                 run: swift build
        +      - name: Test
        +        run: swift test --parallel
        """
}

/// Answers the root-cause pass with the demo follow-ups, without an agent.
public struct DemoFollowUpAgent: FollowUpAnswering {
    private let delay: Duration

    public init(delay: Duration = .milliseconds(900)) {
        self.delay = delay
    }

    public func answer(prompt: String, schema: String, directory: URL?) async throws -> Data {
        try await Task.sleep(for: delay)
        let points = DemoFollowUps.evidence.numbered
        let items = DemoFollowUps.followUps.map { followUp -> [String: Any] in
            [
                "key": followUp.id.split(separator: ":").last.map(String.init) ?? followUp.id,
                "priority": followUp.priority.rawValue, "title": followUp.title, "rationale": followUp.rationale,
                "change": followUp.change, "tool": followUp.tool ?? "", "files": followUp.files,
                "complexity": followUp.complexity.rawValue,
                "evidence": followUp.evidence.compactMap { points.firstIndex(of: $0).map { $0 + 1 } },
            ]
        }
        return try JSONSerialization.data(withJSONObject: ["followUps": items])
    }
}

/// Pretends to build and publish (demo mode, previews, tests).
public struct DemoFollowUpServices: FollowUpPublishing, FollowUpWorkspacePreparing, FollowUpGitRunning {
    public init() {}

    public func repositoryInfo(_ repository: RepositoryRef) async throws -> FollowUpRepositoryInfo {
        FollowUpRepositoryInfo(defaultBranch: "main", canPush: true)
    }

    public func openDraftPullRequest(
        in repository: RepositoryRef, draft: FollowUpText.Draft, head: String, base: String
    ) async throws -> FollowUpReference {
        try await Task.sleep(for: .milliseconds(500))
        return FollowUpReference(number: 1251, url: URL(string: "https://github.com/\(repository.fullName)/pull/1251"))
    }

    public func createIssue(in repository: RepositoryRef, draft: FollowUpText.Draft) async throws -> FollowUpReference {
        try await Task.sleep(for: .milliseconds(500))
        return FollowUpReference(
            number: 1252, url: URL(string: "https://github.com/\(repository.fullName)/issues/1252"))
    }

    public func pullRequestOutcome(_ number: Int, in repository: RepositoryRef) async throws -> Bool? { nil }

    public func prepare(repository: RepositoryRef, name: String, baseBranch: String) async throws -> FollowUpWorkspace {
        try await Task.sleep(for: .milliseconds(600))
        return FollowUpWorkspace(
            directory: URL(fileURLWithPath: "/tmp/sylvra-demo/\(repository.name)"), baseSHA: "demo")
    }

    public func remove(_ workspace: FollowUpWorkspace) async {}

    public func changedFiles(in workspace: FollowUpWorkspace) async throws -> [String] { [".github/workflows/pr.yml"] }

    public func snapshot(in workspace: FollowUpWorkspace) async throws -> FollowUpSnapshot {
        FollowUpSnapshot(tree: "demo", files: [".github/workflows/pr.yml"])
    }

    public func diff(of snapshot: FollowUpSnapshot, in workspace: FollowUpWorkspace) async throws -> String {
        DemoFollowUps.diff
    }

    public func publish(
        _ snapshot: FollowUpSnapshot, in workspace: FollowUpWorkspace, branchPrefix: String, message: String
    ) async throws -> String { "\(branchPrefix)-demo" }
}
