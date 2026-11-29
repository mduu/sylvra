import Foundation

/// The agents whose configuration Sylvra looks for and suggests (see specs/followups.md §2).
public enum AgentConfigKind: String, Codable, Sendable, CaseIterable, Identifiable {
    case claude, copilot, cursor, gemini

    public var id: String { rawValue }

    /// Looked for unless the repository's settings say otherwise.
    public static let defaults: Set<AgentConfigKind> = [.claude, .copilot]

    public var title: String {
        switch self {
        case .claude: "Claude, Codex (AGENTS.md, CLAUDE.md)"
        case .copilot: "GitHub Copilot (.github/copilot-instructions.md)"
        case .cursor: "Cursor (.cursor/rules)"
        case .gemini: "Gemini, Antigravity (GEMINI.md)"
        }
    }

    /// Files or folders, relative to the repository.
    public var paths: [String] {
        switch self {
        case .claude: ["AGENTS.md", "CLAUDE.md"]
        case .copilot: [".github/copilot-instructions.md"]
        case .cursor: [".cursor/rules", ".cursorrules"]
        case .gemini: ["GEMINI.md"]
        }
    }
}

/// What a repository already has for gates and agent context: found by looking at its files, without AI
/// (`RepoInventoryScanner`).
public struct RepoInventory: Codable, Hashable, Sendable {
    /// The files were looked at. Without a checkout nothing is known — which is not "nothing is there".
    public var isScanned = false
    /// Agent configuration files that exist.
    public var agentConfigs: [String] = []
    /// Agent configuration files looked for and not found.
    public var missingAgentConfigs: [String] = []
    /// Lines of `AGENTS.md` (it should stay short).
    public var agentsFileLines: Int?
    /// Folders with specs and docs: named in the agent configuration, or well-known (`specs/`, `docs/`).
    public var documentationFolders: [String] = []
    /// CI definitions (`.github/workflows/pr.yml`, `.gitlab-ci.yml`).
    public var workflows: [String] = []
    /// Commands the CI runs (`run:` lines of the workflows), shortened.
    public var ciCommands: [String] = []
    public var lintConfigs: [String] = []
    public var formatConfigs: [String] = []
    public var hookConfigs: [String] = []
    /// Scripts and task files that run checks (`scripts/lint.sh`, `Makefile`).
    public var scripts: [String] = []
    public var testFolders: [String] = []

    public init() {}

    public var hasAgentConfig: Bool { !agentConfigs.isEmpty }

    /// The repository was scanned and has no agent configuration: setting it up is always suggested.
    public var needsFoundation: Bool { isScanned && !hasAgentConfig }

    /// How the repository's existing checks are run, as far as its files tell: scripts first, then CI commands.
    public var gateCommands: [String] {
        let checks = ["lint", "test", "check", "format", "verify", "build", "typecheck"]
        let named = scripts.filter { script in checks.contains { script.lowercased().contains($0) } }
        let ci = ciCommands.filter { command in checks.contains { command.lowercased().contains($0) } }
        var seen = Set<String>()
        return (named + ci).filter { seen.insert($0).inserted }.prefix(8).map { $0 }
    }

    /// The inventory for the agent's prompt.
    public func markdown() -> String {
        func line(_ title: String, _ values: [String]) -> String {
            "- \(title): " + (values.isEmpty ? "none found" : values.joined(separator: ", "))
        }
        guard isScanned else { return "- (the repository could not be scanned: look at its files yourself)" }
        var lines = [
            line("Agent configuration", agentConfigs),
            line("Agent configuration looked for and missing", missingAgentConfigs),
        ]
        if let agentsFileLines { lines.append("- AGENTS.md has \(agentsFileLines) lines") }
        lines += [
            line("Specs and docs folders", documentationFolders),
            line("CI", workflows),
            line("Commands the CI runs", ciCommands),
            line("Lint and type-check configuration", lintConfigs),
            line("Formatter configuration", formatConfigs),
            line("Git hooks", hookConfigs),
            line("Scripts and task files", scripts),
            line("Test folders", testFolders),
        ]
        return lines.joined(separator: "\n")
    }
}

/// Follow-up settings of one repository (see specs/followups.md §8).
public struct FollowUpSettings: Codable, Hashable, Sendable {
    /// Which agents' configuration is looked for and suggested.
    public var agentConfigs: Set<AgentConfigKind>
    /// Derive follow-ups after a review that found something severe, without a click.
    public var derivesAutomatically: Bool
    /// A hint, not a limit: beyond this many lines, moving details to the specs comes before adding lines.
    public var agentsFileBudget: Int

    public init(
        agentConfigs: Set<AgentConfigKind> = AgentConfigKind.defaults, derivesAutomatically: Bool = true,
        agentsFileBudget: Int = 150
    ) {
        self.agentConfigs = agentConfigs
        self.derivesAutomatically = derivesAutomatically
        self.agentsFileBudget = agentsFileBudget
    }
}
