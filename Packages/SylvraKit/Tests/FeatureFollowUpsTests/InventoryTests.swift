import Foundation
import Testing

@testable import FeatureFollowUps

struct InventoryTests {
    /// A folder with the given files (path → content); folders are created as needed.
    private func repository(_ files: [String: String]) throws -> URL {
        let root = FileManager.default.temporaryDirectory.appending(path: "sylvra-inventory-\(UUID().uuidString)")
        for (path, content) in files {
            let url = root.appending(path: path)
            try FileManager.default.createDirectory(
                at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try content.write(to: url, atomically: true, encoding: .utf8)
        }
        return root
    }

    @Test func findsAgentConfigGatesAndTheFoldersTheAgentConfigNames() throws {
        let root = try repository([
            "AGENTS.md": "# Rules\nRead `guidelines/architecture.md` first.\nLine three",
            "CLAUDE.md": "@AGENTS.md",
            "guidelines/architecture.md": "x", "docs/setup.md": "x", "src/main.swift": "x",
            ".github/workflows/pr.yml":
                "jobs:\n  build:\n    steps:\n      - run: swift build\n      - name: Lint\n        run: |\n          scripts/lint.sh\n",
            ".swiftlint.yml": "", ".swift-format": "{}", "scripts/lint.sh": "", "scripts/test.sh": "",
            "Tests/ATests.swift": "", ".pre-commit-config.yaml": "", ".eslintrc.json": "{}",
        ])
        defer { try? FileManager.default.removeItem(at: root) }
        let inventory = RepoInventoryScanner().scan(root)

        #expect(inventory.agentConfigs == ["AGENTS.md", "CLAUDE.md"])
        #expect(inventory.missingAgentConfigs == [".github/copilot-instructions.md"])
        #expect(inventory.hasAgentConfig)
        #expect(inventory.agentsFileLines == 3)
        // `guidelines` is no well-known name: it counts because AGENTS.md points into it.
        #expect(inventory.documentationFolders == ["docs", "guidelines"])
        #expect(inventory.workflows == [".github/workflows/pr.yml"])
        #expect(inventory.ciCommands == ["swift build", "scripts/lint.sh"])
        #expect(inventory.lintConfigs == [".eslintrc.json", ".swiftlint.yml"])
        #expect(inventory.formatConfigs == [".swift-format"])
        #expect(inventory.hookConfigs == [".pre-commit-config.yaml"])
        #expect(inventory.scripts == ["scripts/lint.sh", "scripts/test.sh"])
        #expect(inventory.testFolders == ["Tests"])
        #expect(inventory.gateCommands == ["scripts/lint.sh", "scripts/test.sh", "swift build"])
    }

    @Test func aRepositoryWithoutAgentConfigSaysSo() throws {
        let root = try repository(["README.md": "# Catalog", "Makefile": "test:\n\tgo test ./..."])
        defer { try? FileManager.default.removeItem(at: root) }
        let inventory = RepoInventoryScanner().scan(root)
        #expect(!inventory.hasAgentConfig)
        #expect(inventory.missingAgentConfigs == ["AGENTS.md", "CLAUDE.md", ".github/copilot-instructions.md"])
        #expect(inventory.scripts == ["Makefile"])
        #expect(inventory.markdown().contains("- Agent configuration: none found"))
    }

    @Test func cursorAndGeminiAreOnlyLookedForWhenTheRepositoryAsksForThem() throws {
        let root = try repository([".cursorrules": "rules", "GEMINI.md": "rules"])
        defer { try? FileManager.default.removeItem(at: root) }
        // By default only Claude and Copilot count: this repository has no agent configuration then.
        #expect(!RepoInventoryScanner().scan(root).hasAgentConfig)

        let all = RepoInventoryScanner().scan(root, agentConfigs: Set(AgentConfigKind.allCases))
        #expect(all.agentConfigs == [".cursorrules", "GEMINI.md"])
        // The old `.cursorrules` is enough: `.cursor/rules` is not reported missing.
        #expect(!all.missingAgentConfigs.contains(".cursor/rules"))

        let cursorOnly = RepoInventoryScanner().scan(
            try repository(["README.md": ""]), agentConfigs: [.cursor])
        #expect(cursorOnly.missingAgentConfigs == [".cursor/rules"])
    }

    @Test func folderNamesAreNotFoundInsideOtherNames() {
        #expect(RepoInventoryScanner.names("specs", in: "See specs/ux.md"))
        #expect(RepoInventoryScanner.names("specs", in: "See `src/specs/ux.md`"))
        #expect(!RepoInventoryScanner.names("specs", in: "See myspecs/ux.md"))
        #expect(!RepoInventoryScanner.names("specs", in: "The specs are great"))
    }

    @Test func runCommandsTakeTheFirstLineOfAScriptAndEachCommandOnce() {
        let workflow = """
            steps:
              - run: swift test
              - name: Again
                run: swift test
              - run: |
                  make lint
                  make more
            """
        #expect(RepoInventoryScanner.runCommands(in: workflow) == ["swift test", "make lint"])
    }
}
