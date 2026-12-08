import FeatureAIReview
import FeatureDiff
import FeatureFollowUps
import Foundation
import Platform

/// Runs Sylvra's AI review on local changes, with the same engine as the app: shards, several models in parallel,
/// merged and consolidated findings, patterns, risk.
public struct LocalReviewRunner: Sendable {
    /// Where Sylvra keeps its settings (the app's bundle identifier).
    public static let appDefaultsDomain = "com.marcduerst.sylvra"

    private let engine: ReviewEngine
    private let provider: any AgentProvider
    private let defaults: @Sendable () -> ReviewSettings
    private let followUpsEnabled: @Sendable () -> Bool
    private let bar: @Sendable () -> ReadinessBar
    private let runner: any ProcessRunning
    private let heartbeat: Duration

    /// - Parameters:
    ///   - defaults: Sylvra's AI review settings (the app's, unless a test passes others).
    ///   - heartbeat: how often a progress line says the agents are still running.
    ///   - followUpsEnabled: the app's switch *Settings › AI › Follow-ups* (off: no follow-ups, no agent call).
    ///   - bar: how good a change must be to post its rating (*Settings › AI review › Ready to post*).
    public init(
        provider: any AgentProvider = ClaudeCodeProvider(), runner: any ProcessRunning = SystemProcessRunner(),
        heartbeat: Duration = .seconds(30),
        defaults: @escaping @Sendable () -> ReviewSettings = { LocalReviewRunner.appSettings() },
        followUpsEnabled: @escaping @Sendable () -> Bool = {
            UserDefaults(suiteName: LocalReviewRunner.appDefaultsDomain).map { FollowUpPreferences.isEnabled(in: $0) }
                ?? true
        },
        bar: @escaping @Sendable () -> ReadinessBar = {
            UserDefaults(suiteName: LocalReviewRunner.appDefaultsDomain).map { ReadinessBar.saved(in: $0) } ?? .default
        }
    ) {
        self.bar = bar
        self.followUpsEnabled = followUpsEnabled
        engine = ReviewEngine(provider: provider)
        self.provider = provider
        self.defaults = defaults
        self.runner = runner
        self.heartbeat = heartbeat
    }

    /// The AI review settings saved by the Sylvra app (its defaults when it never saved any).
    public static func appSettings() -> ReviewSettings {
        UserDefaults(suiteName: appDefaultsDomain)?.data(forKey: AIReviewModel.defaultSettingsKey)
            .flatMap { try? JSONDecoder().decode(ReviewSettings.self, from: $0) } ?? ReviewSettings()
    }

    public enum RunError: Error, LocalizedError {
        case allAgentsFailed([String])

        public var errorDescription: String? {
            switch self {
            case .allAgentsFailed(let messages):
                "The review failed: " + (messages.first ?? "no agent finished") + ". Is Claude Code installed and "
                    + "signed in (`claude --version`)?"
            }
        }
    }

    /// Reviews the changes; `report` receives progress lines (for standard error). On the main actor, where
    /// the engine reports its progress.
    @MainActor
    public func run(
        _ options: LocalReviewOptions, report: @escaping @MainActor @Sendable (String) -> Void
    ) async throws -> LocalReviewReport {
        await report("Collecting the changes…")
        let changes = try await LocalChanges.load(
            in: options.directory, base: options.base, committedOnly: options.committedOnly, runner: runner)
        let root = changes.root
        let setup = await setup(options, root: root, report: report)
        let team = setup.team
        var input = reviewInput(options, changes, team: team)
        let (files, settings) = (input.files, input.settings)
        guard !files.isEmpty else {
            return LocalReviewReport(
                changes: changes, settings: settings, fileCount: 0, result: nil, failures: [], bar: setup.bar,
                team: team, isTeamBar: setup.isTeamBar)
        }
        await report(
            "Reviewing \(files.count) file(s) against \(changes.base) with "
                + "\(settings.models.joined(separator: " + ")) (effort \(settings.effortSummary))"
                + (options.hints.isEmpty ? "" : ", \(options.hints.count) hint(s)") + "…")
        input.context = await Task.detached { RepoContextDiscovery().documents(in: root) }.value
        // Kept for the next round: the files as reviewed now.
        let snapshot =
            options.round == nil ? [:] : await Self.contents(of: files.map(\.path), in: changes, runner: runner)
        input.previousRound = try previousRound(options, now: snapshot, report: report)
        let progress = LocalReviewProgress(report: report)
        let beat = heartbeat(progress)
        let started = Date.now
        var result = await engine.run(input) { update in progress.update(update) }
        beat.cancel()
        result.reviewedAt = .now
        result.headSHA = changes.commit
        result.team = team
        result.duration = Date.now.timeIntervalSince(started)
        result.tokens = progress.totalTokens
        let failures = progress.failures
        if progress.allFailed { throw RunError.allAgentsFailed(failures) }
        let followUps =
            options.derivesFollowUps && followUpsEnabled()
            ? await followUps(for: result, changes: changes, settings: settings, report: report) : []
        progress.finish(result)
        return LocalReviewReport(
            changes: changes, settings: settings, fileCount: files.count, result: result, failures: failures,
            followUps: followUps, bar: setup.bar, team: team, isTeamBar: setup.isTeamBar,
            round: options.round == nil ? nil : LocalRound(result: result, files: snapshot))
    }

    /// Says every `heartbeat` that the agents are still running, until cancelled.
    @MainActor
    private func heartbeat(_ progress: LocalReviewProgress) -> Task<Void, Never> {
        let interval = heartbeat
        return Task { @MainActor in
            while !Task.isCancelled {
                try? await Task.sleep(for: interval)
                guard !Task.isCancelled else { return }
                progress.heartbeat()
            }
        }
    }

    /// The repository's team settings, the review settings with them (the team's language, unless given on the
    /// command line), and the bar: the stricter of the user's and the team's.
    @MainActor
    private func setup(
        _ options: LocalReviewOptions, root: URL, report: @escaping @MainActor @Sendable (String) -> Void
    ) async -> Setup {
        let team = await Task.detached { TeamSettings.load(in: root) }.value
        for problem in team?.problems ?? [] { report("\(TeamSettings.path): \(problem)") }
        let personal = options.bar ?? bar()
        let applied = team?.bar(personal: personal) ?? personal
        return Setup(team: team, bar: applied, isTeamBar: applied != personal)
    }

    private struct Setup {
        let team: TeamSettings?
        let bar: ReadinessBar
        let isTeamBar: Bool
    }

    /// What to review and how: the changed files, the user's settings with the command line's, then the team's
    /// settings applied the same way as in the app — the command line's language still wins.
    @MainActor
    private func reviewInput(
        _ options: LocalReviewOptions, _ changes: LocalChanges, team: TeamSettings?
    ) -> ReviewEngine.Input {
        var input = ReviewEngine.Input(
            files: ReviewableFiles.make(from: UnifiedDiffParser.parse(changes.diff)),
            title: options.title ?? Self.title(for: changes), body: options.description ?? Self.body(for: changes),
            settings: options.settings(from: defaults()), workingDirectory: changes.root, hints: Self.hints(options))
        team?.apply(to: &input)
        if let language = options.language { input.settings.agentLanguage = language }
        return input
    }

    /// The round kept by the previous run (`--round`), with the agent's decisions (`--settle`); `nil` for the first.
    @MainActor
    private func previousRound(
        _ options: LocalReviewOptions, now snapshot: [String: String],
        report: @escaping @MainActor @Sendable (String) -> Void
    ) throws -> PreviousRound? {
        guard let roundFile = options.round, let earlier = try LocalRound.load(from: roundFile) else { return nil }
        let decisions = try options.settle.map(LocalRound.Decision.load) ?? []
        let (previous, unmatched) = earlier.previous(settling: decisions, now: snapshot)
        let statuses = previous.items.compactMap(\.status)
        report(
            "Round \(previous.number + 1): the reviewers know round \(previous.number) "
                + "(\(statuses.filter { $0 == .done }.count) done, "
                + "\(statuses.filter { $0 == .dismissed }.count) dismissed)")
        for decision in unmatched {
            report("No finding of round \(previous.number) matches: \(decision.path) · \(decision.title)")
        }
        return previous
    }

    /// What to improve in the repository itself: derived when the review found something severe, or the
    /// repository has no agent configuration (then without an agent call). Failing here never fails the review.
    @MainActor
    private func followUps(
        for result: ReviewResult, changes: LocalChanges, settings: ReviewSettings,
        report: @escaping @MainActor @Sendable (String) -> Void
    ) async -> [FollowUp] {
        var evidence = ReviewEvidence(result, change: Self.title(for: changes))
        if evidence.warrantsFollowUps {
            report("Deriving follow-ups for the repository…")
        } else {
            evidence = ReviewEvidence(change: evidence.change)
        }
        let deriver = FollowUpDeriver(agent: AgentFollowUpAnswering(provider: provider, settings: { settings }))
        let inventory = await deriver.inventory(of: changes.root, settings: FollowUpSettings())
        var candidates: [FollowUp] = []
        do {
            candidates = try await deriver.candidates(
                from: evidence, inventory: inventory, directory: changes.root, settings: FollowUpSettings(),
                memory: FollowUpMemory())
        } catch {
            report("Follow-ups could not be derived: \(error.localizedDescription)")
        }
        // What the files alone tell (a missing agent configuration) is said in any case.
        return FollowUpRanker.rank(candidates, inventory: inventory, memory: FollowUpMemory())
    }

    /// The reviewed files' contents: as committed with `--committed`, otherwise as in the working copy.
    static func contents(
        of paths: [String], in changes: LocalChanges, runner: any ProcessRunning
    ) async -> [String: String] {
        var contents: [String: String] = [:]
        for path in paths {
            if changes.includesUncommitted {
                contents[path] = try? String(contentsOf: changes.root.appending(path: path), encoding: .utf8)
            } else {
                contents[path] = try? await Git(runner: runner).output(
                    ["show", "HEAD:\(path)"], in: changes.root, trimmed: false)
            }
        }
        return contents
    }

    /// The command line's hints and the paths it asks to look at closely.
    static func hints(_ options: LocalReviewOptions) -> [String] {
        options.hints + [TeamSettings.focusHint(options.focus)].compactMap { $0 }
    }

    static func title(for changes: LocalChanges) -> String {
        changes.branch.map { "Local changes on \($0)" } ?? "Local changes"
    }

    /// The commit messages tell the reviewers what the change is meant to do.
    static func body(for changes: LocalChanges) -> String {
        var parts: [String] = []
        if !changes.commitMessages.isEmpty {
            parts.append("Commits:\n" + changes.commitMessages.map { "- \($0)" }.joined(separator: "\n"))
        }
        if changes.includesUncommitted {
            parts.append("Includes uncommitted changes and new files not yet committed (work in progress).")
        }
        return parts.joined(separator: "\n\n")
    }
}

/// What a local review found, and on what.
public struct LocalReviewReport: Sendable {
    public let changes: LocalChanges
    public let settings: ReviewSettings
    public let fileCount: Int
    /// `nil` when there was nothing to review.
    public let result: ReviewResult?
    /// Agents that failed (the others' findings are still merged).
    public let failures: [String]
    /// What to improve in the repository itself, so future changes don't show the same weaknesses.
    public var followUps: [FollowUp] = []
    /// How good the change must be before its rating is posted: the stricter of the user's and the team's.
    public var bar = ReadinessBar.default
    /// The repository's team settings (`.github/sylvra.yml`; `nil`: none).
    public var team: TeamSettings?
    /// The bar is the team's (stricter than the user's).
    public var isTeamBar = false

    /// This review, to pass on to the next one (`--round`).
    public var round: LocalRound?

    /// Whether the change meets the bar (`nil`: nothing was reviewed).
    public var readiness: PostReadiness? { result.map { PostReadiness($0, bar: bar, isTeamBar: isTeamBar) } }
}
