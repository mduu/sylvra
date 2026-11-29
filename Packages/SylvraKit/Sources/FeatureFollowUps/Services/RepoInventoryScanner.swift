import Foundation

/// Looks at a checkout's files for what the repository already has: agent configuration, specs folders, CI,
/// lint and format configuration, hooks. Deterministic, no AI, no network. Reads from disk: call it off the
/// main actor.
public struct RepoInventoryScanner: Sendable {
    public init() {}

    static let lintNames = [
        ".swiftlint.yml", ".rubocop.yml", "ruff.toml", ".flake8", ".pylintrc", ".golangci.yml", ".golangci.yaml",
        "biome.json", "clippy.toml", "detekt.yml", "tsconfig.json", "mypy.ini", "phpstan.neon", ".editorconfig",
    ]
    static let lintPrefixes = [".eslintrc", "eslint.config.", ".stylelintrc"]
    static let formatNames = [".swift-format", ".swiftformat", "rustfmt.toml", ".clang-format", ".prettierignore"]
    static let formatPrefixes = [".prettierrc", "prettier.config."]
    static let hookNames = [".pre-commit-config.yaml", ".husky", "lefthook.yml", "lefthook.yaml", ".githooks"]
    static let taskFiles = ["Makefile", "justfile", "Justfile", "Taskfile.yml", "package.json"]
    static let otherCI = [".gitlab-ci.yml", "azure-pipelines.yml", ".circleci/config.yml", "Jenkinsfile"]
    static let documentationNames = ["specs", "spec", "docs", "doc", "ai", "adr", "architecture"]
    static let testNames = ["Tests", "tests", "test", "spec", "__tests__"]

    public func scan(_ root: URL, agentConfigs kinds: Set<AgentConfigKind> = AgentConfigKind.defaults) -> RepoInventory
    {
        let manager = FileManager.default
        func exists(_ path: String) -> Bool { manager.fileExists(atPath: root.appending(path: path).path) }
        let entries = ((try? manager.contentsOfDirectory(atPath: root.path)) ?? []).sorted()
        func matching(_ names: [String], prefixes: [String] = []) -> [String] {
            entries.filter { entry in names.contains(entry) || prefixes.contains { entry.hasPrefix($0) } }
        }

        var inventory = RepoInventory()
        inventory.isScanned = true
        for kind in AgentConfigKind.allCases where kinds.contains(kind) {
            let found = kind.paths.filter(exists)
            inventory.agentConfigs += found
            // `.cursorrules` is the old place of `.cursor/rules`: one of them is enough.
            let missing = kind.paths.filter { !found.contains($0) }
            inventory.missingAgentConfigs += kind == .cursor ? (found.isEmpty ? Array(missing.prefix(1)) : []) : missing
        }
        let agentText = inventory.agentConfigs.compactMap { Self.text(at: root.appending(path: $0)) }
        if let agents = Self.text(at: root.appending(path: "AGENTS.md")) {
            inventory.agentsFileLines = agents.split(separator: "\n", omittingEmptySubsequences: false).count
        }
        let folders = entries.filter { Self.isDirectory(root.appending(path: $0)) && !$0.hasPrefix(".") }
        inventory.documentationFolders = folders.filter { folder in
            Self.documentationNames.contains(folder.lowercased())
                || agentText.contains { Self.names(folder, in: $0) }
        }
        let workflowFolder = root.appending(path: ".github/workflows")
        let workflowFiles = ((try? manager.contentsOfDirectory(atPath: workflowFolder.path)) ?? []).sorted()
            .filter { $0.hasSuffix(".yml") || $0.hasSuffix(".yaml") }
        inventory.workflows = workflowFiles.map { ".github/workflows/\($0)" } + Self.otherCI.filter(exists)
        inventory.ciCommands = Array(
            workflowFiles.compactMap { Self.text(at: workflowFolder.appending(path: $0)) }
                .flatMap(Self.runCommands).prefix(30))
        inventory.lintConfigs = matching(Self.lintNames, prefixes: Self.lintPrefixes)
        inventory.formatConfigs = matching(Self.formatNames, prefixes: Self.formatPrefixes)
        inventory.hookConfigs = matching(Self.hookNames)
        let scripts = ((try? manager.contentsOfDirectory(atPath: root.appending(path: "scripts").path)) ?? [])
            .sorted().filter { !$0.hasPrefix(".") }.prefix(20).map { "scripts/\($0)" }
        inventory.scripts = scripts + matching(Self.taskFiles)
        inventory.testFolders = folders.filter(Self.testNames.contains)
        return inventory
    }

    /// The commands of a workflow's `run:` steps (first line of multi-line scripts), each once.
    static func runCommands(in workflow: String) -> [String] {
        var commands: [String] = []
        let lines = workflow.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
        for (index, line) in lines.enumerated() {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            guard let range = trimmed.range(of: "run:"), trimmed.hasPrefix("run:") || trimmed.hasPrefix("- run:")
            else { continue }
            var command = trimmed[range.upperBound...].trimmingCharacters(in: .whitespaces)
            if command == "|" || command == ">" || command.isEmpty {
                command = lines.dropFirst(index + 1).first?.trimmingCharacters(in: .whitespaces) ?? ""
            }
            command = String(command.prefix(120))
            if !command.isEmpty, !commands.contains(command) { commands.append(command) }
        }
        return commands
    }

    /// Whether an agent configuration text names the folder (`specs/architecture.md`, `docs/`).
    static func names(_ folder: String, in text: String) -> Bool {
        var search = text[...]
        while let range = search.range(of: folder + "/") {
            let before = range.lowerBound == text.startIndex ? nil : text[text.index(before: range.lowerBound)]
            // Not the end of another path component (`myspecs/`, `src/specs/` is fine).
            if before.map({ !($0.isLetter || $0.isNumber || $0 == "_" || $0 == "-") }) ?? true { return true }
            search = search[range.upperBound...]
        }
        return false
    }

    private static func isDirectory(_ url: URL) -> Bool {
        var isDirectory: ObjCBool = false
        return FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory) && isDirectory.boolValue
    }

    /// Small text files only: configuration, not code.
    private static func text(at url: URL) -> String? {
        guard !isDirectory(url), let data = try? Data(contentsOf: url), data.count < 400_000 else { return nil }
        return String(data: data, encoding: .utf8)
    }
}
