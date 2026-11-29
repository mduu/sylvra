import Foundation

/// The root-cause pass: scans the repository, asks a read-only agent which gate or context would have prevented
/// what the review found, and validates the answer (see specs/followups.md §2).
public struct FollowUpDeriver: Sendable {
    private let agent: any FollowUpAnswering
    private let scanner: RepoInventoryScanner
    private let unscanned: RepoInventory

    /// - Parameter unscanned: the inventory when there is no checkout to scan (demo mode has a canned one).
    public init(
        agent: any FollowUpAnswering, scanner: RepoInventoryScanner = RepoInventoryScanner(),
        unscanned: RepoInventory = RepoInventory()
    ) {
        self.agent = agent
        self.scanner = scanner
        self.unscanned = unscanned
    }

    /// What a pass found, before ranking.
    public struct Derivation: Sendable {
        public let inventory: RepoInventory
        public let candidates: [FollowUp]
    }

    /// - Parameter directory: a checkout of the repository (`nil`: nothing to scan, so nothing is derived
    ///   beyond what the agent can tell from the review alone).
    public func derive(
        from evidence: ReviewEvidence, directory: URL?, settings: FollowUpSettings, memory: FollowUpMemory
    ) async throws -> Derivation {
        let inventory = await inventory(of: directory, settings: settings)
        let candidates = try await candidates(
            from: evidence, inventory: inventory, directory: directory, settings: settings, memory: memory)
        return Derivation(inventory: inventory, candidates: candidates)
    }

    /// What the repository has today (off the main actor). Without a checkout nothing is known.
    public func inventory(of directory: URL?, settings: FollowUpSettings) async -> RepoInventory {
        guard let directory else { return unscanned }
        let scanner = scanner
        return await Task.detached { scanner.scan(directory, agentConfigs: settings.agentConfigs) }.value
    }

    /// The agent's validated suggestions. Without evidence there is nothing to ask: no agent call.
    public func candidates(
        from evidence: ReviewEvidence, inventory: RepoInventory, directory: URL?, settings: FollowUpSettings,
        memory: FollowUpMemory
    ) async throws -> [FollowUp] {
        guard !evidence.isEmpty else { return [] }
        let json = try await agent.answer(
            prompt: FollowUpPrompt.prompt(evidence: evidence, inventory: inventory, settings: settings, memory: memory),
            schema: FollowUpPrompt.schema, directory: directory)
        try Task.checkCancellation()
        return try FollowUpPrompt.decode(json, evidence: evidence, inventory: inventory)
    }
}
