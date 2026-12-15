import Foundation

/// Runs one agent per shard and model with limited concurrency and merges the results.
public struct ReviewEngine: Sendable {
    public struct Progress: Sendable, Equatable {
        public enum State: Sendable, Equatable {
            case queued, running, done, failed(String)
            /// A step that turned out not to be needed (e.g. combining when only one model answered).
            case skipped
        }

        public let id: String
        public let title: String
        public var state: State
        /// Tokens the step used (known once it is done).
        public var tokens: TokenUsage?

        public init(id: String, title: String, state: State, tokens: TokenUsage? = nil) {
            self.id = id
            self.title = title
            self.state = state
            self.tokens = tokens
        }
    }

    /// The step after the agents that combines several models' findings and puts the agents' reading orders
    /// into one (not an agent itself).
    public static let consolidationID = "consolidate"

    static func consolidationTitle(models: Int) -> String {
        models > 1 ? String(localized: "Combining the models' findings") : String(localized: "Ordering the files")
    }

    private let provider: any AgentProvider

    public init(provider: any AgentProvider) {
        self.provider = provider
    }

    public var providerName: String { provider.name }

    func providerVersion() async -> String? { await provider.detectVersion() }

    /// One agent run: a shard reviewed by one model, or the pass across shards.
    public struct Job: Sendable {
        public let id: String
        public let shard: ShardPlanner.Shard
        public let model: String
        /// The pass across shards: the shards the other agents review (`shard` holds all their files).
        public var acrossShards: [ShardPlanner.Shard]?
        /// Draws the flows, moves and contracts: the pass across shards, which sees the whole change, otherwise
        /// the first model of each shard (the other models would draw the same).
        public var drawsVisuals = false
    }

    /// What the agents returned, for the steps after them.
    private struct Collected {
        let jobs: [Job]
        var outputs: [(AgentReviewOutput, AgentSource)] = []
        /// The pass across shards' summaries: about the whole change, unlike the shards'.
        var acrossSummaries: [String] = []
    }

    /// What to review.
    public struct Input: Sendable {
        public var files: [ReviewableFile]
        public var title: String
        public var body: String
        public var context: [ContextDocument]
        public var history: [String]
        public var settings: ReviewSettings
        public var workingDirectory: URL?
        /// Points the author asks the reviewers to pay particular attention to.
        public var hints: [String]
        /// The review before this one of the same pull request (`nil`: the first).
        public var previousRound: PreviousRound?
        /// The team's paths of published contracts (`TeamSettings.published`).
        public var publishedPaths: [String] = []

        public init(
            files: [ReviewableFile], title: String, body: String, context: [ContextDocument] = [],
            history: [String] = [], settings: ReviewSettings, workingDirectory: URL?, hints: [String] = []
        ) {
            self.hints = hints
            self.files = files
            self.title = title
            self.body = body
            self.context = context
            self.history = history
            self.settings = settings
            self.workingDirectory = workingDirectory
        }
    }

    /// Jobs (shard × model) in the order they will run. With several shards and `acrossShards`, the pass across
    /// shards comes first: it reads the most and would otherwise finish last. It rates the whole change's risk, so
    /// it runs with Fable when Fable is selected (it judges risk best), otherwise with the first model.
    public static func jobs(shards: [ShardPlanner.Shard], models: [String], acrossShards: Bool = false) -> [Job] {
        let across = acrossShards && shards.count > 1
        let perShard = shards.enumerated().flatMap { index, shard in
            models.map { model in
                var job = Job(id: "\(index)#\(model)", shard: shard, model: model)
                job.drawsVisuals = !across && model == models.first
                return job
            }
        }
        guard across, let model = models.first(where: { AgentSource.ratesRisk($0) }) ?? models.first else {
            return perShard
        }
        var job = Job(
            id: "across#\(model)",
            shard: ShardPlanner.Shard(name: String(localized: "Across shards"), files: shards.flatMap(\.files)),
            model: model, acrossShards: shards)
        job.drawsVisuals = true
        return [job] + perShard
    }

    public func run(_ input: Input, progress: @escaping @MainActor @Sendable (Progress) -> Void) async -> ReviewResult {
        let (files, settings) = (input.files, input.settings)
        let shards = ShardPlanner.plan(files, maxShards: settings.maxParallelAgents, threshold: settings.shardThreshold)
        let models = settings.models.isEmpty ? ["opus"] : settings.models
        let jobs = Self.jobs(shards: shards, models: models, acrossShards: settings.checksAcrossShards)
        for job in jobs {
            await progress(Progress(id: job.id, title: Self.title(job.shard.name, job.model, models), state: .queued))
        }
        // Shown up front, so the reviewer sees what still comes after the agents.
        if jobs.count > 1 {
            await progress(
                Progress(id: Self.consolidationID, title: Self.consolidationTitle(models: models.count), state: .queued)
            )
        }

        var collected = Collected(jobs: jobs)
        await withTaskGroup(of: (Job, (AgentReviewOutput, AgentSource)?).self) { group in
            var pending = jobs[...]
            func startNext() {
                guard let job = pending.popFirst() else { return }
                group.addTask {
                    let label = Self.title(job.shard.name, job.model, models)
                    return (job, await review(job, of: input, label: label, progress: progress))
                }
            }
            for _ in 0..<max(1, settings.maxParallelAgents) { startNext() }
            for await (job, output) in group {
                if let output {
                    collected.outputs.append(output)
                    if job.acrossShards != nil { collected.acrossSummaries.append(output.0.summary) }
                }
                startNext()
            }
        }
        var merged = ReviewMerger.merge(collected.outputs, files: files, published: input.publishedPaths)
        merged.findings = ReviewMerger.flaggingBrokenContracts(
            merged.findings, contracts: merged.visuals?.contracts ?? [], files: files,
            dismissed: input.previousRound?.items.filter { $0.status == .dismissed }.map(\.finding) ?? [])
        merged.hints = ReviewMerger.hintAnswers(input.hints, outputs: collected.outputs)
        if let summary = FindingConsolidator.distinct(collected.acrossSummaries).first { merged.summary = summary }
        var result = await consolidate(merged, collected, settings: settings, progress: progress)
        // Candidates beyond the shown number were kept for the consolidation only.
        if let takeaways = result.knowledge?.takeaways {
            result.knowledge?.takeaways = Array(takeaways.prefix(KnowledgeAssessment.maxTakeaways))
        }
        return input.previousRound?.marking(result) ?? result
    }

    /// One agent run; `nil` when it failed (shown in its progress row).
    private func review(
        _ job: Job, of input: Input, label: String, progress: @escaping @MainActor @Sendable (Progress) -> Void
    ) async -> (AgentReviewOutput, AgentSource)? {
        await progress(Progress(id: job.id, title: label, state: .running))
        let effort = input.settings.effort(for: job.model)
        var request = ReviewRequest(
            pullRequestTitle: input.title, pullRequestBody: input.body, shard: job.shard,
            repositoryContext: input.context, history: input.history, model: job.model, effort: effort,
            language: input.settings.agentLanguage, workingDirectory: input.workingDirectory)
        // The agent drawing the contracts may be the one across shards.
        request.publishedPaths = input.publishedPaths
        if let shards = job.acrossShards {
            request.acrossShards = shards
        } else {
            request.otherFiles = Self.otherFiles(input.files, outside: job.shard)
            request.hints = input.hints
        }
        request.previousRound = input.previousRound
        request.drawsVisuals = job.drawsVisuals
        do {
            let output = try await provider.review(request)
            await progress(Progress(id: job.id, title: label, state: .done, tokens: output.tokens))
            return (output, AgentSource(provider: provider.name, model: job.model, effort: effort))
        } catch {
            await progress(Progress(id: job.id, title: label, state: .failed(String(describing: error))))
            return nil
        }
    }

    /// Several models phrase the same problem differently: one more call groups what the merger missed. The
    /// same call puts several agents' reading orders into one along the change's flow.
    private func consolidate(
        _ merged: ReviewResult, _ collected: Collected, settings: ReviewSettings,
        progress: @escaping @MainActor @Sendable (Progress) -> Void
    ) async -> ReviewResult {
        let (outputs, jobs) = (collected.outputs, collected.jobs)
        // The pass across shards saw the whole change: its summaries are the ones to combine.
        let summaries = collected.acrossSummaries.isEmpty ? outputs.map(\.0.summary) : collected.acrossSummaries
        let title = Self.consolidationTitle(models: Set(jobs.map(\.model)).count)
        let groupsFindings =
            Set(outputs.map(\.1.model)).count > 1
            && (FindingConsolidator.isWorthwhile(merged) || FindingConsolidator.distinct(summaries).count > 1)
        let ordersReading = FindingConsolidator.needsReadingOrder(merged, outputs: outputs.map(\.0))
        // Takeaways from several agents (shards or models) may say the same in other words.
        let groupsTakeaways =
            outputs.count { !($0.0.knowledge?.takeaways ?? []).isEmpty } > 1
            && (merged.knowledge?.takeaways.count ?? 0) > 1
        guard groupsFindings || ordersReading || groupsTakeaways else {
            if jobs.count > 1 { await progress(Progress(id: Self.consolidationID, title: title, state: .skipped)) }
            return merged
        }
        let step = Progress(id: Self.consolidationID, title: title, state: .running)
        await progress(step)
        var result = await FindingConsolidator(provider: provider).consolidate(
            merged, summaries: summaries, language: settings.agentLanguage, groupsFindings: groupsFindings,
            ordersReading: ordersReading, groupsTakeaways: groupsTakeaways)
        await progress(Progress(id: step.id, title: step.title, state: .done, tokens: result.tokens))
        // The review's total is summed from the steps by whoever runs it.
        result.tokens = nil
        return result
    }

    /// The pull request's files a shard doesn't review, with their size, so it can judge the change as a whole.
    static func otherFiles(_ files: [ReviewableFile], outside shard: ShardPlanner.Shard) -> [String] {
        let reviewed = Set(shard.files.map(\.path))
        return files.filter { !reviewed.contains($0.path) }.map { "\($0.path) (+\($0.changedNewLines.count))" }
    }

    private static func title(_ shard: String, _ model: String, _ models: [String]) -> String {
        models.count > 1 ? "\(shard) · \(model.capitalized)" : shard
    }
}
