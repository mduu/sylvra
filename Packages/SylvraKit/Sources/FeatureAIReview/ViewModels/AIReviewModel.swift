import Foundation
import OSLog
import Observation
import Platform
import SylvraCore

/// State of AI reviews: settings, running jobs and results per pull request.
@MainActor
@Observable
public final class AIReviewModel {
    public enum Tab: String, CaseIterable, Identifiable {
        case findings, patterns
        /// Improvements to the repository itself (content provided by the app, see `InspectorExtraTab`).
        case followUps
        case chat
        public var id: String { rawValue }
    }

    public enum RunState: Equatable {
        case idle, running, done, failed(String)
    }

    /// Supplies the files to review (diff) for a PR — provided by the app.
    public typealias FilesProvider = @Sendable (PullRequestID) async throws -> [ReviewableFile]
    /// Prepares a checkout the agent may read — provided by the app; `nil` = no checkout.
    public typealias WorkspaceProvider = @Sendable (PullRequestID) async throws -> URL?
    /// The files changed between two commits of a PR (from, to) — provided by the app; tells a new round which
    /// lines changed since the previous one.
    public typealias ChangesProvider = @Sendable (PullRequestID, String, String) async throws -> [ReviewableFile]

    public private(set) var results: [PullRequestID: ReviewResult] = [:]
    public private(set) var progress: [ReviewEngine.Progress] = []
    /// When the running (or last) review started.
    public private(set) var runStartedAt: Date?
    /// When each step of the running (or last) review started and ended (by progress ID).
    public private(set) var stepTimes: [String: StepTime] = [:]

    /// Start and end of one step.
    public struct StepTime: Equatable, Sendable {
        public var start: Date?
        public var end: Date?
    }
    /// What the review prepares before its agents start (loading the diff, checking out, reading guidelines);
    /// `nil` once the agents run. Without it the inspector showed only *Cancel* for that time.
    public private(set) var preparation: String?
    public private(set) var runState: RunState = .idle
    public private(set) var runningPullRequest: PullRequestID?
    public private(set) var agentVersion: String?
    /// A warning shown with the review: the checkout for repository context failed (only the diff is reviewed),
    /// or the team settings have problems.
    public private(set) var workspaceWarning: String?
    private var runTask: Task<Void, Never>?
    public var selectedFindingID: UUID?
    public var tab: Tab = .findings
    /// Changes with every `showFinding` so the inspector scrolls to it, also when it's already selected.
    public internal(set) var findingRequest = UUID()

    /// The pattern whose evidence is marked in the diff (also clicked there).
    public var selectedPatternID: String?

    /// Findings the reviewer handled (done or dismissed); the rest are still to do. Persisted.
    public internal(set) var findingStatuses: [UUID: FindingStatus] = [:] {
        didSet { saveFindingStatuses() }
    }
    /// Called when a review finished with a result (wired by the app, e.g. to derive follow-ups).
    public var onFinished: (@MainActor (PullRequestID) -> Void)?
    /// Posting the rating and knowledge to the pull request (see `AIReviewModel+Rating`).
    public internal(set) var ratingPost = RatingPost()
    /// Posts or updates the rating comment and returns its link (wired by the app); `nil` hides posting.
    public var publishRating: (@MainActor (PullRequestID, String) async throws -> URL?)?
    /// Whether the signed-in user wrote the pull request (wired by the app): only there is posting automatic.
    public var isOwnPullRequest: @MainActor (PullRequestID) -> Bool = { _ in false }
    /// Post the rating after each review of the user's own pull requests without asking (persisted).
    public var postsRatingOnOwnPullRequests = false {
        didSet { defaults.set(postsRatingOnOwnPullRequests, forKey: Self.postsRatingKey) }
    }
    static let postsRatingKey = "aiReview.postsRatingOnOwnPullRequests"
    /// How good a change must be before its rating is posted automatically (persisted, shared with the CLI).
    public var readinessBar = ReadinessBar.default {
        didSet { defaults.set(readinessBar.rawValue, forKey: ReadinessBar.key) }
    }
    /// The pull request's head commit right now (wired by the app), to tell whether a review is outdated.
    public var currentHeadSHA: @MainActor (PullRequestID) -> String? = { _ in nil }
    public var defaultSettings: ReviewSettings {
        didSet { save(defaultSettings, key: Self.defaultSettingsKey) }
    }
    /// Where the default settings are stored (also read by the `sylvra` command line tool).
    public nonisolated static let defaultSettingsKey = "aiReview.defaultSettings"

    public static let availableModels = ["opus", "fable", "sonnet", "haiku"]
    public nonisolated static let efforts = ["low", "medium", "high", "xhigh", "max"]

    private let engine: ReviewEngine
    private let files: FilesProvider
    private let workspace: WorkspaceProvider
    private let changes: ChangesProvider?
    let defaults: UserDefaults
    private var overrides: [String: ReviewSettings]
    /// Points the reviewer asks the agents to look at, per pull request: every run of it uses them (persisted).
    var hintsByPullRequest: [String: [String]] = [:] {
        didSet { save(hintsByPullRequest, key: Self.hintsKey) }
    }
    /// The pull request whose hints are being edited (the toolbar's AI review button presents the sheet).
    public var editingHintsFor: PullRequestID?
    /// The repository's team settings on the branch the pull request goes into (wired by the app; `nil`: none).
    public var teamSettings: @MainActor (PullRequestID) async -> TeamSettings? = { _ in nil }
    private let cache: JSONCache?
    private static let logger = SylvraLog.logger("ai-review")

    public init(
        engine: ReviewEngine, files: @escaping FilesProvider, workspace: @escaping WorkspaceProvider,
        changes: ChangesProvider? = nil, defaults: UserDefaults = .standard, cache: JSONCache? = nil
    ) {
        self.changes = changes
        self.cache = cache
        if let saved = cache?.load([String: ReviewResult].self, key: "ai-review-results") {
            results = Dictionary(
                uniqueKeysWithValues: saved.compactMap { key, value in PullRequestID(key).map { ($0, value) } })
        }
        self.engine = engine
        self.files = files
        self.workspace = workspace
        self.defaults = defaults
        defaultSettings =
            Self.load(ReviewSettings.self, key: Self.defaultSettingsKey, from: defaults) ?? ReviewSettings()
        overrides = Self.load([String: ReviewSettings].self, key: "aiReview.overrides", from: defaults) ?? [:]
        hintsByPullRequest = Self.load([String: [String]].self, key: Self.hintsKey, from: defaults) ?? [:]
        findingStatuses = Self.loadFindingStatuses(from: defaults, keeping: results)
        postsRatingOnOwnPullRequests = defaults.bool(forKey: Self.postsRatingKey)
        readinessBar = ReadinessBar.saved(in: defaults)
    }

    public var providerName: String { engine.providerName }

    // MARK: Settings (defaults + per-PR override)

    public func settings(for id: PullRequestID) -> ReviewSettings { overrides[id.description] ?? defaultSettings }

    public func setSettings(_ settings: ReviewSettings, for id: PullRequestID) {
        overrides[id.description] = settings
        save(overrides, key: "aiReview.overrides")
    }

    public func toggleModel(_ model: String, for id: PullRequestID) {
        var settings = settings(for: id)
        if settings.models.contains(model) {
            if settings.models.count > 1 { settings.models.removeAll { $0 == model } }
        } else {
            settings.models.append(model)
        }
        setSettings(settings, for: id)
    }

    // MARK: Running

    public func detectAgent() async {
        agentVersion = await engine.detectVersion()
    }

    public func run(_ id: PullRequestID, title: String, body: String) async {
        guard runState != .running else { return }
        runningPullRequest = id
        runState = .running
        progress = []
        stepTimes = [:]
        runStartedAt = .now
        workspaceWarning = nil
        tab = .findings
        // A new run starts from scratch: old findings (and their diff highlights) go away right away and
        // only come back if the run fails or is cancelled.
        let previous = results.removeValue(forKey: id)
        selectedFindingID = nil
        // What the reviewer made of the previous round's findings, so the new round doesn't repeat them.
        let prior = previous.map { ($0, PreviousRound.items(of: $0, statuses: findingStatuses)) }
        let task = Task { await perform(id, title: title, body: body, previous: prior) }
        runTask = task
        await task.value
        // A replacing run may have started meanwhile (see `replaceRunningReview`).
        if runTask == task { runTask = nil }
        if results[id] == nil, let previous, runState != .done { results[id] = previous }
    }

    /// Stops a running review; agent processes are terminated.
    public func cancel() {
        runTask?.cancel()
    }

    /// Stops the review running for another pull request and reviews `id` instead (one review at a time).
    public func replaceRunningReview(with id: PullRequestID, title: String, body: String) async {
        let running = runTask
        cancel()
        await running?.value
        await run(id, title: title, body: body)
    }

    /// The running review's agents, without the steps after them (combining the findings).
    public var agentProgress: [ReviewEngine.Progress] {
        progress.filter { $0.id != ReviewEngine.consolidationID }
    }

    /// Agents of the running review that finished (done or failed), for the activity overview.
    public var finishedAgentCount: Int {
        agentProgress.count { $0.state != .queued && $0.state != .running }
    }

    private func perform(
        _ id: PullRequestID, title: String, body: String, previous: (ReviewResult, [PreviousRound.Item])?
    ) async {
        let headSHA = currentHeadSHA(id)
        defer { preparation = nil }
        do {
            preparation = String(localized: "Loading the diff…")
            async let filesToReview = files(id)
            async let checkout = workspace(id)
            let reviewable = try await filesToReview
            preparation = String(localized: "Checking out the pull request…")
            var directory: URL?
            do {
                directory = try await checkout
            } catch {
                workspaceWarning = String(
                    localized: "Reviewing the diff only — checkout failed: \(error.localizedDescription)")
            }
            preparation = String(localized: "Reading the project's guidelines…")
            let root = directory
            let context = await Task.detached { root.map { RepoContextDiscovery().documents(in: $0) } ?? [] }.value
            let team = await loadTeamSettings(for: id)
            var input = ReviewEngine.Input(
                files: reviewable, title: title, body: body, context: context, settings: settings(for: id),
                workingDirectory: directory, hints: hints(for: id))
            team?.apply(to: &input)
            // Nothing left to review: no run that would look like a clean result.
            guard !input.files.isEmpty || reviewable.isEmpty else { throw TeamSettings.Failure.everythingIgnored }
            input.previousRound = await previousRound(id, previous, head: headSHA)
            preparation = nil
            let result = await engine.run(input) { [weak self] update in
                self?.apply(update)
            }
            if Task.isCancelled {
                runState = .failed(String(localized: "Cancelled"))
                return
            }
            let agents = agentProgress
            let failures = agents.filter { if case .failed = $0.state { true } else { false } }
            let reviewed = finished(result, headSHA: headSHA, team: team, failed: !failures.isEmpty)
            results[id] = reviewed
            cache?.saveInBackground(
                Dictionary(uniqueKeysWithValues: results.map { ($0.key.description, $0.value) }),
                key: "ai-review-results")
            runState = failures.count == agents.count && !agents.isEmpty ? .failed(Self.failureText(failures)) : .done
            if runState == .done {
                onFinished?(id)
                await offerRating(for: id)
            }
        } catch {
            runState = .failed(error.localizedDescription)
        }
    }

    /// What the new round learns from the previous one (`nil`: the first review).
    private func previousRound(
        _ id: PullRequestID, _ previous: (ReviewResult, [PreviousRound.Item])?, head: String?
    ) async -> PreviousRound? {
        guard let (result, items) = previous else { return nil }
        // Files a failed agent never reviewed aren't "unchanged since the review": no higher bar then.
        let changed = result.isIncomplete == true ? nil : await changedLines(id, from: result.headSHA, to: head)
        return PreviousRound(number: result.round ?? 1, items: items, changedLines: changed)
    }

    /// Lines changed since the previous round's commit, by path (`nil`: unknown, e.g. after a force push). On the
    /// same commit also `nil`: running again there (another model, more effort) is a deliberate second look.
    private func changedLines(_ id: PullRequestID, from base: String?, to head: String?) async -> [String: Set<Int>]? {
        guard let base, let head, base != head, let changes else { return nil }
        do {
            let files = try await changes(id, base, head)
            return Dictionary(
                files.map { ($0.path, PreviousRound.touchedLines($0)) }, uniquingKeysWith: { $0.union($1) })
        } catch {
            Self.logger.notice(
                "Changes since the previous review unknown: \(error.localizedDescription, privacy: .public)")
            return nil
        }
    }

    private func apply(_ update: ReviewEngine.Progress) {
        let now = Date.now
        switch update.state {
        case .running: stepTimes[update.id, default: StepTime()].start = now
        case .done, .failed: stepTimes[update.id, default: StepTime()].end = now
        case .queued, .skipped: break
        }
        if let index = progress.firstIndex(where: { $0.id == update.id }) {
            progress[index] = update
        } else {
            progress.append(update)
        }
    }

    /// The pull request got new commits since its last review (a run again sees the current diff).
    public func isOutdated(_ id: PullRequestID?) -> Bool {
        guard let id, let reviewed = results[id]?.headSHA, let current = currentHeadSHA(id) else { return false }
        return reviewed != current
    }

    // MARK: Findings

    /// Selects the next / previous finding (`J` / `K`) and returns it.
    @discardableResult
    public func selectFinding(offset: Int, for id: PullRequestID?) -> ReviewFinding? {
        let findings = visibleFindings(for: id)
        guard !findings.isEmpty else { return nil }
        let current = findings.firstIndex { $0.id == selectedFindingID } ?? (offset > 0 ? -1 : findings.count)
        let finding = findings[min(max(current + offset, 0), findings.count - 1)]
        showFinding(finding.id)
        return finding
    }

    /// Anchored, not dismissed findings — done ones included (for the diff).
    public func findings(for id: PullRequestID?) -> [ReviewFinding] {
        listedFindings(for: id).filter(\.isAnchored)
    }

    public func findings(in path: String, for id: PullRequestID?) -> [ReviewFinding] {
        listedFindings(for: id).filter { $0.path == path && $0.isAnchored }
    }

    /// Puts a result in place (tests).
    func restoreForTesting(_ result: ReviewResult?, for id: PullRequestID) { results[id] = result }

    // MARK: Persistence helpers

    func save(_ value: some Encodable, key: String) {
        defaults.set(try? JSONEncoder().encode(value), forKey: key)
    }

    static func load<Value: Decodable>(_ type: Value.Type, key: String, from defaults: UserDefaults) -> Value? {
        defaults.data(forKey: key).flatMap { try? JSONDecoder().decode(type, from: $0) }
    }

    private static func failureText(_ failures: [ReviewEngine.Progress]) -> String {
        failures.compactMap { if case .failed(let message) = $0.state { message } else { nil } }.first ?? ""
    }
}

extension ReviewEngine {
    func detectVersion() async -> String? { await providerVersion() }
}

extension AIReviewModel {
    /// Selects a finding and asks the inspector to show it (e.g. its highlight was clicked in the diff).
    public func showFinding(_ id: UUID) {
        selectedFindingID = id
        tab = .findings
        findingRequest = UUID()
    }

    /// Selects a pattern and shows it in the Patterns tab (e.g. its highlight was clicked in the diff).
    public func showPattern(_ id: String) {
        selectedPatternID = id
        selectedFindingID = nil
        tab = .patterns
        findingRequest = UUID()
    }
}

extension AIReviewModel {
    /// The findings still to do (neither done nor dismissed), without the late small finds shown collapsed.
    public func visibleFindings(for id: PullRequestID?) -> [ReviewFinding] {
        guard let id else { return [] }
        // Sorted again: reviews from before important minors were listed after the majors.
        return (results[id]?.findings ?? []).filter { findingStatuses[$0.id] == nil && !$0.isLateSmallFind }
            .sorted(by: ReviewFinding.listOrder)
    }
}

extension AIReviewModel {
    /// The team settings of the branch the pull request goes into; what couldn't be read is shown with the
    /// review.
    func loadTeamSettings(for id: PullRequestID) async -> TeamSettings? {
        let team = await teamSettings(id)
        if let problems = team?.problems, !problems.isEmpty, workspaceWarning == nil {
            workspaceWarning = String(
                localized: "\(TeamSettings.path) has problems: \(problems.joined(separator: "; "))")
        }
        return team
    }

    /// The result with what the run knows about it: the commit, when and how long, tokens, failed agents and the
    /// team settings.
    func finished(_ result: ReviewResult, headSHA: String?, team: TeamSettings?, failed: Bool) -> ReviewResult {
        var reviewed = result
        reviewed.headSHA = headSHA
        reviewed.reviewedAt = .now
        reviewed.duration = runStartedAt.map { Date.now.timeIntervalSince($0) }
        reviewed.tokens = TokenUsage.sum(progress.map(\.tokens))
        reviewed.isIncomplete = failed
        reviewed.team = team
        return reviewed
    }
}
