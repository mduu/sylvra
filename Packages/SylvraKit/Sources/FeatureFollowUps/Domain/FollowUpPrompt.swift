import Foundation

/// The prompt, answer schema and decoding of the root-cause pass: from what a review found to what would have
/// prevented it (see specs/followups.md §2).
public enum FollowUpPrompt {
    public static func prompt(
        evidence: ReviewEvidence, inventory: RepoInventory, settings: FollowUpSettings, memory: FollowUpMemory
    ) -> String {
        var lines = [
            "A code review of a change to this repository is finished. Do not review the change again. Find out "
                + "what to improve in the repository itself, so future changes — many of them written by AI "
                + "coding agents — don't show the same weaknesses again.",
            "",
        ]
        if let change = evidence.change { lines += ["Reviewed change: \(change)", ""] }
        lines.append("What the review found (refer to these by number in `evidence`):")
        let details = evidence.details
        for (index, item) in evidence.numbered.enumerated() {
            var line = "E\(index + 1) [\(item.source.rawValue)"
            if let severity = item.severity { line += ", \(severity)" }
            line += "] \(item.title)"
            if let location = item.location { line += " (\(location))" }
            lines.append(line)
            if !details[index].isEmpty { lines.append("   \(details[index].prefix(600))") }
        }
        if evidence.isEmpty { lines.append("(nothing)") }
        lines += ["", "What the repository has today (found by scanning its files):", inventory.markdown(), ""]
        let known = memory.promptLines()
        if !known.isEmpty {
            lines += ["Follow-ups already known for this repository (reuse the key when you mean the same):"]
            lines += known
            lines.append("")
        }
        lines.append(rules(inventory: inventory, settings: settings))
        return lines.joined(separator: "\n")
    }

    private static func rules(inventory: RepoInventory, settings: FollowUpSettings) -> String {
        let agents = settings.agentConfigs.sorted { $0.rawValue < $1.rawValue }.map(\.title).joined(separator: "; ")
        return """
            How to work:
            - For each point ask: which gate or which context would have prevented this? Read the files you need \
            (agent configuration, specs, CI workflows, lint configuration) in the added directory before you \
            suggest a change to them. You only read; you change nothing.
            - Prefer a deterministic tool over a rule in prose. Priorities:
              `gate`: a lint rule, formatter, type check, test, CI step, architecture or dependency rule, or a \
            pre-commit hook that fails before a person sees the problem. Use the tools the repository already has.
              `foundation`: only when no agent configuration exists at all: set it up, short, with how to build, \
            lint and test (name the existing scripts and CI commands).
              `proseToGate`: a rule that is already written down (agent configuration, specs) and was broken \
            anyway: check it with a tool instead of writing it again.
              `context`: only when no tool can check it: a section in the specs or docs folder, and at most one \
            line with a pointer in the agent configuration.
            - Agent configuration this repository uses: \(agents). AGENTS.md stays short and crisp (as a hint: \
            about \(settings.agentsFileBudget) lines); CLAUDE.md only points to AGENTS.md. Details go to the \
            specs or docs folder the repository already has.
            - One follow-up per root cause, at most 6, the most effective first. Skip points that are one-off \
            mistakes no gate or context would have prevented, and anything the repository already has.
            - `key`: a short, stable name in lower case with dashes ("swiftlint-force-unwrapping"). `title`: an \
            imperative sentence. `rationale`: one or two sentences on which weakness it prevents. `change`: what \
            exactly to change, precise enough for a coding agent (rule names, the step to add, the section to \
            write). `tool`: the tool that checks (empty for context). `files`: paths relative to the repository. \
            `evidence`: the numbers of the points above it rests on (e.g. [1, 3]). `complexity`: how complex it \
            is for a coding agent to build, not how long a person would take — `low`: one focused change done in \
            one pass (a rule, a config line, a short section); `medium`: several files or a new check to wire in \
            (a CI step, a script), or existing code the new check flags must be fixed; `high`: a new tool, many \
            existing violations, or decisions the team must make first.
            """
    }

    public static let schema = """
        {"type":"object","required":["followUps"],"properties":{"followUps":{"type":"array","maxItems":6,
        "items":{"type":"object","required":["key","priority","title","rationale","change","files","evidence"],
        "properties":{"key":{"type":"string"},
        "priority":{"type":"string","enum":["gate","foundation","proseToGate","context"]},
        "title":{"type":"string"},"rationale":{"type":"string"},"change":{"type":"string"},
        "tool":{"type":"string"},"files":{"type":"array","items":{"type":"string"},"maxItems":6},
        "complexity":{"type":"string","enum":["low","medium","high"]},
        "evidence":{"type":"array","items":{"type":"integer"}}}}}}}
        """

    struct Output: Decodable {
        struct Item: Decodable {
            let key: String
            let priority: String
            let title: String
            let rationale: String?
            let change: String?
            let tool: String?
            let files: [String]?
            let complexity: String?
            let evidence: [Int]?
        }
        let followUps: [Item]
    }

    /// The agent's answer as follow-ups. Whatever doesn't hold up is dropped: no title or key, an unknown
    /// priority, no evidence among the review's points, a *foundation* although the repository has an agent
    /// configuration (or could not be scanned). Paths outside the repository are removed.
    public static func decode(_ json: Data, evidence: ReviewEvidence, inventory: RepoInventory) throws -> [FollowUp] {
        let output = try JSONDecoder().decode(Output.self, from: json)
        let points = evidence.numbered
        return output.followUps.compactMap { item -> FollowUp? in
            let title = item.title.trimmingCharacters(in: .whitespacesAndNewlines)
            let key = item.key.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !title.isEmpty, key.contains(where: { $0.isLetter || $0.isNumber }),
                let priority = FollowUpPriority(rawValue: item.priority)
            else { return nil }
            var cited: [FollowUpEvidence] = []
            for number in item.evidence ?? [] where points.indices.contains(number - 1) {
                if !cited.contains(points[number - 1]) { cited.append(points[number - 1]) }
            }
            if priority == .foundation {
                guard inventory.needsFoundation else { return nil }
            } else if cited.isEmpty {
                return nil
            }
            let tool = item.tool?.trimmingCharacters(in: .whitespacesAndNewlines)
            return FollowUp(
                id: FollowUp.fingerprint(kind: priority.kind, key: key), priority: priority, title: title,
                rationale: (item.rationale ?? "").trimmingCharacters(in: .whitespacesAndNewlines),
                change: (item.change ?? "").trimmingCharacters(in: .whitespacesAndNewlines),
                tool: tool?.isEmpty == false ? tool : nil, files: (item.files ?? []).compactMap(safePath),
                complexity: item.complexity.flatMap(FollowUpComplexity.init(rawValue:)) ?? .medium, evidence: cited)
        }
    }

    /// A path inside the repository, or `nil` (absolute, `..`, home, empty).
    static func safePath(_ raw: String) -> String? {
        var path = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        while path.hasPrefix("./") { path.removeFirst(2) }
        guard !path.isEmpty, !path.hasPrefix("/"), !path.hasPrefix("~"), path.count <= 200,
            !path.split(separator: "/").contains("..")
        else { return nil }
        return path
    }
}
