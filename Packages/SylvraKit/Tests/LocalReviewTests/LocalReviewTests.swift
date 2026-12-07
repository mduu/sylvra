import FeatureAIReview
import FeatureFollowUps
import Foundation
import Platform
import Testing

@testable import LocalReview

struct LocalReviewCommandTests {
    let here = URL(fileURLWithPath: "/work/repo", isDirectory: true)

    @Test func parsesAReviewWithOverrides() throws {
        let command = try LocalReviewCommand.parse(
            [
                "review", "--base", "origin/develop", "--models=Opus, fable", "--effort", "xhigh", "--agents", "4",
                "--language", "German", "--json", "-o", "out/review.json", "--committed", "-q",
                "--hint", "thread safety", "--hint=the migration", "--rating-comment", "out/rating.md",
                "--bar", "very-strict", "--require-ready",
            ], currentDirectory: here)
        guard case .review(let options) = command else {
            Issue.record("expected a review")
            return
        }
        #expect(options.base == "origin/develop")
        #expect(options.models == ["opus", "fable"])
        #expect(options.effort == "xhigh")
        #expect(options.agents == 4)
        #expect(options.language == "German")
        #expect(options.format == .json)
        #expect(options.output?.path == "/work/repo/out/review.json")
        #expect(options.ratingComment?.path == "/work/repo/out/rating.md")
        #expect(options.bar == .veryStrict)
        #expect(options.requiresReady)
        #expect(options.committedOnly)
        #expect(options.isQuiet)
        #expect(options.hints == ["thread safety", "the migration"])
        #expect(options.derivesFollowUps)
        #expect(
            try LocalReviewCommand.parse(["review", "--no-follow-ups"], currentDirectory: here)
                == .review(
                    {
                        var plain = LocalReviewOptions(directory: here)
                        plain.derivesFollowUps = false
                        return plain
                    }()))
    }

    @Test func sylvrasSettingsAreTheDefaults() throws {
        let saved = ReviewSettings(
            models: ["opus", "fable"], effort: "high", maxParallelAgents: 3, agentLanguage: "German")
        guard case .review(let plain) = try LocalReviewCommand.parse(["review"], currentDirectory: here),
            case .review(let overridden) = try LocalReviewCommand.parse(
                ["review", "--models", "sonnet", "--effort", "low"], currentDirectory: here)
        else {
            Issue.record("expected reviews")
            return
        }
        #expect(plain.settings(from: saved) == saved)
        let settings = overridden.settings(from: saved)
        #expect(settings.models == ["sonnet"])
        #expect(settings.effort == "low")
        #expect(settings.maxParallelAgents == 3)
        #expect(settings.agentLanguage == "German")
    }

    @Test func takesAnEffortPerModel() throws {
        guard
            case .review(let options) = try LocalReviewCommand.parse(
                ["review", "--effort", "opus=high,fable=medium"], currentDirectory: here)
        else {
            Issue.record("expected a review")
            return
        }
        var defaults = ReviewSettings(models: ["opus", "fable"], effort: "low")
        defaults.setEffort("max", for: "opus")
        let settings = options.settings(from: defaults)
        #expect(settings.effort(for: "opus") == "high")
        #expect(settings.effort(for: "fable") == "medium")
        // One level for all replaces the efforts per model.
        var all = LocalReviewOptions(directory: here)
        all.effort = "xhigh"
        #expect(all.settings(from: defaults).effortSummary == "xhigh")
        #expect(throws: (any Error).self) {
            try LocalReviewCommand.parse(["review", "--effort", "opus=extreme"], currentDirectory: here)
        }
    }

    @Test func refusesWhatItDoesntKnow() throws {
        #expect(throws: LocalReviewCommand.ParseError.unknownCommand("push")) {
            try LocalReviewCommand.parse(["push"], currentDirectory: here)
        }
        #expect(throws: LocalReviewCommand.ParseError.unknownOption("--fix")) {
            try LocalReviewCommand.parse(["review", "--fix"], currentDirectory: here)
        }
        #expect(throws: LocalReviewCommand.ParseError.missingValue("--base")) {
            try LocalReviewCommand.parse(["review", "--base"], currentDirectory: here)
        }
        #expect(throws: (any Error).self) {
            try LocalReviewCommand.parse(["review", "--effort", "extreme"], currentDirectory: here)
        }
        #expect(throws: (any Error).self) {
            try LocalReviewCommand.parse(["review", "--agents", "0"], currentDirectory: here)
        }
        #expect(try LocalReviewCommand.parse([], currentDirectory: here) == .help)
    }
}

/// A throwaway repository: `main` with one commit, a branch with a commit, an uncommitted change and a new file.
struct ScratchRepository {
    let root: URL
    let git = Git(runner: SystemProcessRunner())

    static func make() async throws -> ScratchRepository {
        let root = FileManager.default.temporaryDirectory.appending(path: "LocalReviewTests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let repository = ScratchRepository(root: root)
        try await repository.run(["init", "-q", "-b", "main"])
        try repository.write("price.py", "def total(items):\n    return sum(items)\n")
        try await repository.commit("Add total")
        try await repository.run(["checkout", "-q", "-b", "feature/discount"])
        try repository.write("price.py", "def total(items, discount=0):\n    return sum(items) * (1 - discount)\n")
        try await repository.commit("Add a discount")
        try repository.write("price.py", "def total(items, discount=0):\n    return sum(items) - discount\n")
        try repository.write("coupon.py", "def apply(code):\n    return 10\n")
        return repository
    }

    func write(_ path: String, _ text: String) throws {
        try Data(text.utf8).write(to: root.appending(path: path))
    }

    func commit(_ message: String) async throws {
        try await run(["add", "."])
        try await run(["-c", "user.email=test@example.com", "-c", "user.name=Test", "commit", "-q", "-m", message])
    }

    func run(_ arguments: [String]) async throws {
        _ = try await git.output(arguments, in: root)
    }
}

struct LocalChangesTests {
    @Test func includesCommitsUncommittedAndNewFiles() async throws {
        let repository = try await ScratchRepository.make()
        let changes = try await LocalChanges.load(in: repository.root, base: nil, committedOnly: false)
        #expect(changes.base == "main")
        #expect(changes.branch == "feature/discount")
        #expect(changes.commitMessages == ["Add a discount"])
        #expect(changes.diff.contains("+    return sum(items) - discount"))
        #expect(changes.diff.contains("b/coupon.py"))
        #expect(changes.includesUncommitted)
    }

    @Test func committedOnlyLeavesWorkInProgressOut() async throws {
        let repository = try await ScratchRepository.make()
        let changes = try await LocalChanges.load(in: repository.root, base: "main", committedOnly: true)
        #expect(changes.diff.contains("+    return sum(items) * (1 - discount)"))
        #expect(!changes.diff.contains("coupon.py"))
        #expect(!changes.diff.contains("- discount\n"))
        // Exactly the commit: the rating comment can name it.
        #expect(changes.commit?.count == 40)
        let withWork = try await LocalChanges.load(in: repository.root, base: "main", committedOnly: false)
        #expect(withWork.commit == nil)
    }

    @Test func explainsAMissingBase() async throws {
        let repository = try await ScratchRepository.make()
        await #expect(throws: LocalChanges.LoadError.baseNotFound("develop")) {
            try await LocalChanges.load(in: repository.root, base: "develop", committedOnly: false)
        }
        let outside = FileManager.default.temporaryDirectory.appending(path: "NoRepo-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: outside, withIntermediateDirectories: true)
        await #expect(throws: LocalChanges.LoadError.notARepository(outside.path)) {
            try await LocalChanges.load(in: outside, base: nil, committedOnly: false)
        }
    }
}

@MainActor
struct LocalReviewRunnerTests {
    @Test func reviewsTheBranchWithEveryModelAndRendersTheResult() async throws {
        let repository = try await ScratchRepository.make()
        let runner = LocalReviewRunner(
            provider: DemoAgentProvider(delay: .zero), heartbeat: .seconds(60),
            defaults: { ReviewSettings(models: ["opus", "fable"], effort: "high", maxParallelAgents: 1) },
            // Not the settings of the app on this Mac.
            followUpsEnabled: { true }, bar: { .strict })
        var lines: [String] = []
        // The base is explicit: finding it is tested above, this test is about the run.
        var options = LocalReviewOptions(directory: repository.root)
        options.base = "main"
        let report = try await runner.run(options) { lines.append($0) }
        #expect(report.fileCount == 2)
        #expect(report.settings.models == ["opus", "fable"])
        #expect(report.result != nil)
        #expect(report.failures.isEmpty)
        // A line when each model's agent finishes (counted), then the step that combines their findings, then
        // the closing line.
        let finished = lines.filter { $0.contains("] ✓ ") }
        #expect(finished.contains { $0.hasPrefix("[1/2 · ") && $0.localizedCaseInsensitiveContains("opus") })
        #expect(finished.contains { $0.hasPrefix("[2/2 · ") && $0.localizedCaseInsensitiveContains("fable") })
        #expect(finished.last?.contains("Combining") == true)
        #expect(lines.last?.hasPrefix("Done in 0:0") == true)

        let markdown = LocalReviewOutput.markdown(report)
        #expect(markdown.hasPrefix("# Sylvra AI review: feature/discount against main"))
        #expect(markdown.contains("with opus + fable, effort high"))
        let json = try LocalReviewOutput.json(report)
        #expect(json.contains("\"includesUncommitted\" : true"))
        #expect(json.contains("\"models\" : ["))
        // The rating comment for the pull request, the same as the app posts.
        let comment = try #require(LocalReviewOutput.ratingComment(report))
        #expect(comment.hasPrefix(AIReviewRatingComment.marker))
        #expect(comment.contains("by Opus + Fable"))
        // Whether to post it or keep working, first in the result; uncommitted work names no commit.
        let readiness = try #require(report.readiness)
        #expect(readiness.bar == .strict)
        #expect(markdown.contains("## Ready to post\n\n" + (readiness.isReady ? "✅" : "⛔")))
        #expect(json.contains("\"readiness\" : {"))
        #expect(report.result?.headSHA == nil)

        // This agent can't run the root-cause pass: the review still stands, and what the files alone tell
        // (no agent configuration in this repository) is said.
        #expect(lines.contains { $0.hasPrefix("Follow-ups could not be derived") })
        #expect(report.followUps.map(\.priority) == [.foundation])
        #expect(markdown.contains("## Follow-ups for the repository\n\n"))
        #expect(markdown.contains("### Set up the agent configuration"))
    }

    @Test func aReviewThatFoundSomethingSevereAlsoSaysWhatToImproveInTheRepository() async throws {
        let repository = try await ScratchRepository.make()
        try repository.write("AGENTS.md", "# Rules\n")
        let settings = ReviewSettings(models: ["opus"], effort: "low", maxParallelAgents: 1)
        let runner = LocalReviewRunner(
            provider: FollowUpDemoProvider(), heartbeat: .seconds(60), defaults: { settings },
            followUpsEnabled: { true })
        var lines: [String] = []
        var options = LocalReviewOptions(directory: repository.root)
        options.base = "main"
        let report = try await runner.run(options) { lines.append($0) }
        #expect(lines.contains("Deriving follow-ups for the repository…"))
        #expect(lines.last?.hasPrefix("Done in") == true)
        // Gates first; the repository has an agent configuration, so no foundation.
        #expect(report.followUps.first?.priority == .gate)
        #expect(!report.followUps.contains { $0.priority == .foundation })
        let markdown = LocalReviewOutput.markdown(report)
        #expect(markdown.contains("## Follow-ups for the repository"))
        #expect(markdown.contains("**Gate · "))
        #expect(try LocalReviewOutput.json(report).contains("\"followUps\" : ["))

        // `--no-follow-ups` leaves them out, and the agent is not asked.
        options.derivesFollowUps = false
        lines = []
        let plain = try await runner.run(options) { lines.append($0) }
        #expect(plain.followUps.isEmpty && !lines.contains { $0.contains("follow-ups") })
        #expect(!LocalReviewOutput.markdown(plain).contains("Follow-ups for the repository"))

        // Switched off in the app's settings: the same, without the option.
        options.derivesFollowUps = true
        let switchedOff = LocalReviewRunner(
            provider: FollowUpDemoProvider(), heartbeat: .seconds(60), defaults: { settings },
            followUpsEnabled: { false })
        #expect(try await switchedOff.run(options) { _ in }.followUps.isEmpty)
    }

    @Test func nothingToReviewIsNoError() async throws {
        let repository = try await ScratchRepository.make()
        try await repository.run(["checkout", "-q", "--", "price.py"])
        try FileManager.default.removeItem(at: repository.root.appending(path: "coupon.py"))
        try await repository.run(["checkout", "-q", "main"])
        let runner = LocalReviewRunner(provider: DemoAgentProvider(delay: .zero)) { ReviewSettings() }
        let report = try await runner.run(LocalReviewOptions(directory: repository.root)) { _ in }
        #expect(report.result == nil)
        #expect(LocalReviewOutput.markdown(report).contains("No changes to review against main."))
    }
}

/// The demo review, plus the root-cause pass answered with the demo follow-ups.
private struct FollowUpDemoProvider: AgentProvider {
    private let demo = DemoAgentProvider(delay: .zero)
    var name: String { demo.name }
    func detectVersion() async -> String? { await demo.detectVersion() }
    func review(_ request: ReviewRequest) async throws -> AgentReviewOutput { try await demo.review(request) }
    func chat(_ request: ChatRequest) async throws -> ChatReply { try await demo.chat(request) }
    func investigate(_ request: InvestigationRequest) async throws -> InvestigationReply {
        #expect(request.isIsolated && request.allowedTools.isEmpty)
        // Fixed, whatever the review uses: the task is bounded, a stronger model only costs more.
        #expect(request.model == "sonnet" && request.effort == "medium")
        return InvestigationReply(
            json: try await DemoFollowUpAgent(delay: .zero).answer(
                prompt: request.prompt, schema: request.schema, directory: request.workingDirectory))
    }
}

struct AgentEnvironmentTests {
    @Test func agentsDontJoinTheCallersClaudeSession() {
        #expect(ExecutableLocatorProbe.isCallerSession("CLAUDECODE"))
        #expect(ExecutableLocatorProbe.isCallerSession("CLAUDE_CODE_SESSION_ID"))
        #expect(!ExecutableLocatorProbe.isCallerSession("CLAUDE_CONFIG_DIR"))
        #expect(!ExecutableLocatorProbe.isCallerSession("ANTHROPIC_API_KEY"))
    }
}

/// `ExecutableLocator.isCallerSessionVariable` is internal to Platform; the environment shows its effect.
enum ExecutableLocatorProbe {
    static func isCallerSession(_ name: String) -> Bool {
        setenv(name, "1", 1)
        defer { unsetenv(name) }
        return ExecutableLocator.environment[name] == nil
    }
}

/// Progress lines a person or a coding agent can follow.
@MainActor
struct LocalReviewProgressTests {
    final class Clock {
        var now = Date(timeIntervalSince1970: 0)
    }

    @Test func countsAgentsAndTimeButNotTheCombiningStep() {
        let clock = Clock()
        var lines: [String] = []
        let progress = LocalReviewProgress(report: { lines.append($0) }, now: { clock.now })
        progress.update(.init(id: "0#opus", title: "Core · Opus", state: .queued))
        progress.update(.init(id: "0#fable", title: "Core · Fable", state: .queued))
        progress.update(.init(id: "0#opus", title: "Core · Opus", state: .running))
        progress.update(.init(id: "0#fable", title: "Core · Fable", state: .running))
        clock.now += 31
        progress.heartbeat()
        clock.now += 41
        progress.update(.init(id: "0#opus", title: "Core · Opus", state: .done))
        progress.update(.init(id: "0#fable", title: "Core · Fable", state: .failed("timed out")))
        progress.update(.init(id: "consolidate", title: "Combining the models' findings", state: .running))
        progress.heartbeat()
        #expect(
            lines == [
                "[0/2 · 0:00] ▸ Core · Opus",
                "[0/2 · 0:00] ▸ Core · Fable",
                "… 0 of 2 agents done, 2 running · 0:31",
                "[1/2 · 1:12] ✓ Core · Opus",
                "[2/2 · 1:12] ✗ Core · Fable: timed out",
                "[2/2 · 1:12] ▸ Combining the models' findings",
            ])
        #expect(progress.failures == ["Core · Fable: timed out"])
        #expect(!progress.allFailed)
    }

    @Test func theClosingLineSumsUpTheFindings() {
        var result = ReviewResult(risk: RiskAssessment(level: .medium))
        result.findings = [
            ReviewFinding(
                path: "a", startLine: 1, endLine: 1, severity: .major, category: "", title: "", rationale: ""),
            ReviewFinding(
                path: "b", startLine: 1, endLine: 1, severity: .minor, category: "", title: "", rationale: ""),
            ReviewFinding(
                path: "c", startLine: 1, endLine: 1, severity: .minor, category: "", title: "", rationale: ""),
        ]
        #expect(LocalReviewProgress.outcome(result) == "3 findings (1 major, 2 minor), merge risk medium")
        result.mergeability = MergeabilityAssessment(level: .acceptable)
        result.slop = SlopAssessment(level: .some)
        #expect(
            LocalReviewProgress.outcome(result)
                == "3 findings (1 major, 2 minor), merge risk medium, acceptable, slop some")
        #expect(LocalReviewProgress.outcome(ReviewResult()) == "no findings")
        #expect(LocalReviewProgress.duration(161.7) == "2:41")
    }
}
