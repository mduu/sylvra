import Foundation

/// Chooses and orders the follow-ups shown for a review (see specs/followups.md §3). No AI.
public enum FollowUpRanker {
    public static let limit = 5

    /// - Merges candidates that mean the same (same id) and adds their evidence.
    /// - Makes sure a repository without agent configuration gets its *foundation* follow-up, naming how the
    ///   existing gates are run.
    /// - Drops what rests on weak evidence from a single change (one pull request is weak evidence).
    /// - Orders by priority (gates first), then by evidence, and keeps at most `limit` — the foundation
    ///   follow-up always among them. Dismissed and finished follow-ups are left out.
    public static func rank(
        _ candidates: [FollowUp], inventory: RepoInventory, memory: FollowUpMemory, limit: Int = FollowUpRanker.limit
    ) -> [FollowUp] {
        var merged: [FollowUp] = []
        for candidate in candidates {
            if let index = merged.firstIndex(where: { $0.id == candidate.id }) {
                for evidence in candidate.evidence where !merged[index].evidence.contains(evidence) {
                    merged[index].evidence.append(evidence)
                }
            } else {
                merged.append(candidate)
            }
        }
        if inventory.needsFoundation {
            if let index = merged.firstIndex(where: { $0.priority == .foundation }) {
                merged[index] = withGates(merged[index], inventory: inventory)
            } else {
                merged.append(foundation(for: inventory))
            }
        }
        let shown = merged.filter { followUp in
            let state = memory.state(of: followUp.id)
            guard state != .dismissed, state != .merged else { return false }
            return followUp.priority == .foundation || followUp.evidence.contains(where: \.isStrong)
                || memory.seenCount(followUp.id) >= 2 || state != .proposed
        }
        let ordered = shown.sorted { lhs, rhs in
            if lhs.priority != rhs.priority { return lhs.priority < rhs.priority }
            let (left, right) = (weight(lhs, memory: memory), weight(rhs, memory: memory))
            return left != right ? left > right : lhs.title < rhs.title
        }
        var top = Array(ordered.prefix(limit))
        if let foundation = ordered.first(where: { $0.priority == .foundation }), !top.contains(foundation),
            !top.isEmpty
        {
            top[top.count - 1] = foundation
            top.sort { $0.priority < $1.priority }
        }
        return top
    }

    /// How much speaks for a follow-up: severe findings count most, and every further change it showed up in.
    static func weight(_ followUp: FollowUp, memory: FollowUpMemory) -> Int {
        let evidence = followUp.evidence.reduce(0) { sum, item in
            switch (item.source, item.severity) {
            case (.finding, "critical"): sum + 8
            case (.finding, "major"): sum + 5
            case (.pattern, _): sum + 4
            case (.finding, "minor"): sum + 2
            default: sum + 1
            }
        }
        return evidence + 3 * max(memory.seenCount(followUp.id) - 1, 0)
    }

    /// The foundation follow-up for a repository without agent configuration, from its inventory alone.
    public static func foundation(for inventory: RepoInventory) -> FollowUp {
        let files = inventory.missingAgentConfigs.filter { $0 == "AGENTS.md" || $0 == "CLAUDE.md" }
        let base = FollowUp(
            id: FollowUp.fingerprint(kind: .agentSetup, key: "agent-configuration"), priority: .foundation,
            title: "Set up the agent configuration",
            rationale: "No coding agent finds any rules in this repository: every agent starts from zero and "
                + "repeats the same mistakes.",
            change: "Add a short AGENTS.md (what the project is, how the code is organized, the conventions that "
                + "matter) and a CLAUDE.md that only points to it (`@AGENTS.md`). Keep it short and crisp; point "
                + "to existing docs instead of repeating them.",
            files: files.isEmpty ? ["AGENTS.md", "CLAUDE.md"] : files, complexity: .medium,
            evidence: [FollowUpEvidence(source: .repository, title: "No agent configuration found")])
        return withGates(base, inventory: inventory)
    }

    /// A foundation follow-up must say how the repository's existing gates are run.
    static func withGates(_ followUp: FollowUp, inventory: RepoInventory) -> FollowUp {
        let marker = "How to run the existing checks"
        guard !followUp.change.contains(marker) else { return followUp }
        var result = followUp
        let commands = inventory.gateCommands
        let gates =
            commands.isEmpty
            ? "\(marker): none were found — say how to build and test, and suggest the first gate."
            : "\(marker) (name them in AGENTS.md): " + commands.map { "`\($0)`" }.joined(separator: ", ") + "."
        result.change = [followUp.change, gates].filter { !$0.isEmpty }.joined(separator: "\n\n")
        return result
    }
}
