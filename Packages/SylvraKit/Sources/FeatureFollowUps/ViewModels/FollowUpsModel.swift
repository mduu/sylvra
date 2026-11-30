import Foundation
import OSLog
import Observation
import Platform
import SylvraCore

/// State of the follow-ups: what each review led to, what the user dismissed or built, and the builds under way
/// (see specs/followups.md). Nothing here changes a repository or GitHub without a click.
@MainActor
@Observable
public final class FollowUpsModel {
    public enum DeriveState: Equatable, Sendable {
        case idle, deriving
        case failed(String)
    }

    /// The follow-ups a review led to.
    public struct Result: Codable, Hashable, Sendable {
        public var followUps: [FollowUp]
        public var inventory: RepoInventory
        /// The reviewed change (`owner/repo#number — title`).
        public var change: String?
        public var derivedAt: Date
    }

    /// An interactive agent session the user asked for.
    public struct SessionRequest: Sendable {
        public let prompt: String
        public let directory: URL
        public let title: String
        /// In the external terminal app instead of Sylvra's terminal panel.
        public let external: Bool
    }

    public internal(set) var results: [PullRequestID: Result] = [:]
    public internal(set) var deriveStates: [PullRequestID: DeriveState] = [:]
    /// Builds by `buildKey`.
    public internal(set) var builds: [String: FollowUpBuild] = [:]
    /// What Sylvra remembers per repository (`owner/name`).
    public internal(set) var memories: [String: FollowUpMemory] = [:]
    public internal(set) var repositories: [String: FollowUpRepositoryInfo] = [:]
    /// The expanded follow-up.
    public var selectedID: String?
    /// Expands the first follow-up once they are derived (screenshots).
    @ObservationIgnored public var selectsFirstWhenDerived = false
    /// The pull request or issue about to be created (confirmation sheet).
    public var publication: FollowUpPublication?
    /// The built changes shown for review (sheet).
    public var reviewedChanges: FollowUpChanges?

    /// What the review of a pull request found (wired by the app).
    @ObservationIgnored public var evidence: @MainActor (PullRequestID) -> ReviewEvidence? = { _ in nil }
    /// A checkout of the pull request the agent and the scanner may read (wired by the app).
    @ObservationIgnored public var checkout: @Sendable (PullRequestID) async throws -> URL? = { _ in nil }
    /// Opens an interactive agent session (wired by the app: terminal panel or external terminal).
    @ObservationIgnored public var openSession: @MainActor (SessionRequest) -> Void = { _ in }

    let deriver: FollowUpDeriver
    let publisher: any FollowUpPublishing
    let workspaces: any FollowUpWorkspacePreparing
    let git: any FollowUpGitRunning
    let cache: JSONCache?
    let defaults: UserDefaults?
    /// How often a build in a session is checked for changed files (`nil`: only on request).
    let pollInterval: Duration?

    /// Settings › AI › Follow-ups (on unless switched off).
    func isEnabled() -> Bool { FollowUpPreferences.isEnabled(in: defaults ?? .standard) }
    var settingsByRepository: [String: FollowUpSettings]
    @ObservationIgnored var deriveTasks: [PullRequestID: Task<Void, Never>] = [:]
    @ObservationIgnored var buildTasks: [String: Task<Void, Never>] = [:]
    /// How each build was started (session mode, external terminal), so a failed preparation can be tried again.
    @ObservationIgnored var buildStarts: [String: (mode: FollowUpText.SessionMode, external: Bool)] = [:]
    /// When what became of each repository's follow-up pull requests was last asked (`owner/name`).
    @ObservationIgnored var outcomesCheckedAt: [String: Date] = [:]
    /// Whether Sylvra is the active app (set by the app): open builds are only watched while it is.
    @ObservationIgnored public var isAppActive: @MainActor () -> Bool = { true }
    /// How many follow-ups the last derivation of a pull request produced; `nil` while none finished (cancelled,
    /// failed, or nothing to derive).
    public internal(set) var lastDerivedCounts: [PullRequestID: Int] = [:]
    static let log = Logger(subsystem: "com.marcduerst.sylvra", category: "FollowUps")

    static let resultsKey = "follow-ups-results"
    static let memoryKey = "follow-ups-memory"
    static let buildsKey = "follow-ups-builds"
    static let settingsKey = "followUps.settings"

    public init(
        deriver: FollowUpDeriver, publisher: any FollowUpPublishing, workspaces: any FollowUpWorkspacePreparing,
        git: any FollowUpGitRunning = FollowUpGit(), cache: JSONCache? = nil, defaults: UserDefaults? = nil,
        pollInterval: Duration? = .seconds(4)
    ) {
        self.deriver = deriver
        self.publisher = publisher
        self.workspaces = workspaces
        self.git = git
        self.cache = cache
        self.defaults = defaults
        self.pollInterval = pollInterval
        settingsByRepository =
            defaults?.data(forKey: Self.settingsKey)
            .flatMap { try? JSONDecoder().decode([String: FollowUpSettings].self, from: $0) } ?? [:]
        if let saved = cache?.load([String: Result].self, key: Self.resultsKey) {
            results = Dictionary(
                uniqueKeysWithValues: saved.compactMap { key, value in PullRequestID(key).map { ($0, value) } })
        }
        memories = cache?.load([String: FollowUpMemory].self, key: Self.memoryKey) ?? [:]
        // Sessions that were open when Sylvra quit: their worktrees are still there.
        builds = (cache?.load([String: FollowUpBuild].self, key: Self.buildsKey) ?? [:]).filter { _, build in
            build.phase == .inSession
                && build.workspace.map { FileManager.default.fileExists(atPath: $0.directory.path) } == true
        }
    }

    // MARK: Settings (per repository)

    public func settings(for repository: String) -> FollowUpSettings {
        settingsByRepository[repository] ?? FollowUpSettings()
    }

    public func setSettings(_ settings: FollowUpSettings, for repository: String) {
        settingsByRepository[repository] = settings
        if let data = try? JSONEncoder().encode(settingsByRepository) {
            defaults?.set(data, forKey: Self.settingsKey)
        }
    }

    // MARK: What is shown

    public func memory(for id: PullRequestID) -> FollowUpMemory { memories[id.repositoryName] ?? FollowUpMemory() }

    /// The follow-ups of the pull request's review that are not dismissed, in order.
    public func followUps(for id: PullRequestID?) -> [FollowUp] {
        guard let id, let result = results[id] else { return [] }
        let memory = memory(for: id)
        return result.followUps.filter { memory.state(of: $0.id) != .dismissed }
    }

    /// Dismissed follow-ups of the repository (id and title), to restore them.
    public func dismissed(for id: PullRequestID) -> [(id: String, title: String)] {
        let memory = memory(for: id)
        return memory.dismissed.compactMap { key in memory[key].map { (key, $0.title) } }
    }

    /// The tab's badge: `nil` before follow-ups were derived.
    public func count(for id: PullRequestID?) -> Int? {
        guard let id, results[id] != nil else { return nil }
        return followUps(for: id).count
    }

    public func deriveState(for id: PullRequestID) -> DeriveState { deriveStates[id] ?? .idle }

    /// Pull requests whose follow-ups are being derived (for the activity indicator).
    public var derivingPullRequests: [PullRequestID] {
        deriveStates.filter { $0.value == .deriving }.map(\.key).sorted { $0.description < $1.description }
    }

    // MARK: Deriving

    /// A review of `id` just finished: derives follow-ups without a click when the review found something
    /// severe (a major finding, a violated pattern) or the repository has no agent configuration — unless the
    /// repository's settings switch that off.
    public func reviewFinished(_ id: PullRequestID) {
        guard settings(for: id.repositoryName).derivesAutomatically else { return }
        start(id, automatic: true)
    }

    /// *Derive follow-ups*: the full root-cause pass, whatever the review found.
    public func derive(_ id: PullRequestID) {
        start(id, automatic: false)
    }

    public func cancelDeriving(_ id: PullRequestID) {
        deriveTasks[id]?.cancel()
        deriveTasks[id] = nil
        deriveStates[id] = .idle
    }

    /// Waits for the running derivation of `id` (tests).
    func waitForDeriving(_ id: PullRequestID) async {
        await deriveTasks[id]?.value
    }

    private func start(_ id: PullRequestID, automatic: Bool) {
        guard deriveStates[id] != .deriving, let evidence = evidence(id) else { return }
        deriveStates[id] = .deriving
        lastDerivedCounts[id] = nil
        deriveTasks[id] = Task { [weak self] in
            await self?.runDerivation(id, evidence: evidence, automatic: automatic)
        }
    }

    private func runDerivation(_ id: PullRequestID, evidence: ReviewEvidence, automatic: Bool) async {
        let repository = id.repositoryName
        do {
            // A missing checkout is no reason to give up: the agent then only has the review.
            let directory = try? await checkout(id)
            // Without something severe the automatic pass only scans: no agent call nobody asked for.
            let asked = automatic && !evidence.warrantsFollowUps ? ReviewEvidence(change: evidence.change) : evidence
            let derivation = try await deriver.derive(
                from: asked, directory: directory, settings: settings(for: repository), memory: memory(for: id))
            guard !Task.isCancelled else { return }
            if automatic, !evidence.warrantsFollowUps, !derivation.inventory.needsFoundation {
                deriveStates[id] = .idle
                return
            }
            var memory = memory(for: id)
            memory.note(derivation.candidates, change: id.description)
            let ranked = FollowUpRanker.rank(derivation.candidates, inventory: derivation.inventory, memory: memory)
            memory.note(ranked, change: id.description)
            memories[repository] = memory
            results[id] = Result(
                followUps: ranked, inventory: derivation.inventory, change: evidence.change, derivedAt: .now)
            deriveStates[id] = .idle
            lastDerivedCounts[id] = ranked.count
            if selectsFirstWhenDerived { selectedID = ranked.first?.id }
            save()
        } catch is CancellationError {
            // `cancelDeriving` already reset the state; a newer run may own it by now.
            return
        } catch {
            guard !Task.isCancelled else { return }
            Self.log.error("Deriving follow-ups failed: \(String(describing: error), privacy: .public)")
            deriveStates[id] = .failed(error.localizedDescription)
        }
    }

    // MARK: Dismissing

    public func dismiss(_ followUp: FollowUp, in id: PullRequestID) {
        update(id.repositoryName) { $0.setState(.dismissed, for: followUp) }
        if selectedID == followUp.id { selectedID = nil }
    }

    public func restore(_ followUpID: String, in id: PullRequestID) {
        let title = memory(for: id)[followUpID]?.title ?? ""
        let followUp = FollowUp(id: followUpID, priority: .context, title: title, rationale: "", change: "")
        update(id.repositoryName) { $0.setState(.proposed, for: followUp) }
    }

    func update(_ repository: String, _ change: (inout FollowUpMemory) -> Void) {
        var memory = memories[repository] ?? FollowUpMemory()
        change(&memory)
        memories[repository] = memory
        save()
    }

    func save() {
        cache?.saveInBackground(
            Dictionary(uniqueKeysWithValues: results.map { ($0.key.description, $0.value) }), key: Self.resultsKey)
        cache?.saveInBackground(memories, key: Self.memoryKey)
        cache?.saveInBackground(builds.filter { $0.value.phase == .inSession }, key: Self.buildsKey)
    }
}

extension PullRequestID {
    /// `owner/name`.
    public var repositoryName: String { "\(owner)/\(repository)" }

    var repositoryRef: RepositoryRef { RepositoryRef(owner: owner, name: repository) }
}
