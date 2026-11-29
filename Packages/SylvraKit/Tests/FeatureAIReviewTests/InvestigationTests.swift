import Foundation
import Platform
import Testing

@testable import FeatureAIReview

/// Investigations read beyond the code (monitoring), with the user's own agent setup — but only read.
struct InvestigationTests {
    private let request = InvestigationRequest(
        prompt: "Check prod", schema: "{}", model: "sonnet", effort: "medium", language: "German",
        workingDirectory: URL(fileURLWithPath: "/tmp/worktree"), allowedTools: ["Bash(gh run view:*)"])

    @Test func runsReadOnlyWithTheUsersOwnToolsAndPermissions() {
        let arguments = ClaudeCodeProvider.investigationArguments(for: request)
        // Only what the user allowed in their settings or the request names runs; nothing is asked or edited.
        #expect(arguments.contains("dontAsk"))
        #expect(!arguments.contains("Edit") && !arguments.contains("Write"))
        #expect(arguments.contains("Bash") && arguments.contains("Bash(gh run view:*)"))
        // The user's MCP servers (monitoring) stay available, unlike in a review.
        #expect(!arguments.contains("--strict-mcp-config"))
        #expect(ClaudeCodeProvider.isolationArguments(workspace: nil).contains("--strict-mcp-config"))
        // No settings, hooks or permissions from the repository.
        #expect(arguments.firstIndex(of: "--setting-sources").map { arguments[$0 + 1] } == "user")
        #expect(arguments.suffix(2) == ["--add-dir", "/tmp/worktree"])
    }

    @Test func aTaskThatOnlyNeedsTheRepositoryRunsWithoutMCPServersAndNamesItself() {
        let isolated = InvestigationRequest(
            prompt: "", schema: "{}", model: "sonnet", effort: "low", language: "English", workingDirectory: nil,
            task: "find out what to improve in a repository", isIsolated: true)
        let arguments = ClaudeCodeProvider.investigationArguments(for: isolated)
        #expect(arguments.contains("--strict-mcp-config") && !arguments.contains("Bash"))
        #expect(arguments.contains { $0.contains("inside Sylvra and find out what to improve in a repository.") })
        // The default is unchanged.
        #expect(
            ClaudeCodeProvider.investigationArguments(for: request).contains {
                $0.contains("inside Sylvra and investigate a deployment.")
            })
    }

    @Test func noShellWithoutAShellRule() {
        let plain = InvestigationRequest(
            prompt: "", schema: "{}", model: "sonnet", effort: "low", language: "English", workingDirectory: nil)
        let arguments = ClaudeCodeProvider.investigationArguments(for: plain)
        #expect(!arguments.contains("Bash") && !arguments.contains("--allowedTools"))
    }

    @Test func readsTheStructuredAnswer() throws {
        let line =
            #"{"type":"result","result":"done","structured_output":{"verdict":"healthy"},"usage":{"input_tokens":10,"output_tokens":5}}"#
        let reply = try ClaudeCodeProvider.decodeInvestigation(
            ProcessResult(exitCode: 0, standardOutput: line, standardError: ""))
        let object = try JSONSerialization.jsonObject(with: reply.json) as? [String: String]
        #expect(object == ["verdict": "healthy"])

        let text = #"{"type":"result","result":"Here: {\"verdict\":\"problems\"}"}"#
        let fallback = try ClaudeCodeProvider.decodeInvestigation(
            ProcessResult(exitCode: 0, standardOutput: text, standardError: ""))
        #expect(String(decoding: fallback.json, as: UTF8.self) == #"{"verdict":"problems"}"#)
        #expect(throws: AgentError.self) {
            try ClaudeCodeProvider.decodeInvestigation(
                ProcessResult(exitCode: 1, standardOutput: "", standardError: "not logged in"))
        }
    }

    /// *What the agent did*: every tool call, with what it was called with.
    @Test func listsTheAgentsToolCalls() {
        let output = [
            #"{"type":"system","subtype":"init"}"#,
            #"{"type":"assistant","message":{"content":[{"type":"text","text":"Looking"},{"type":"tool_use","name":"Bash","input":{"command":"gh run view 1 --log-failed"}}]}}"#,
            #"{"type":"assistant","message":{"content":[{"type":"tool_use","name":"mcp__datadog__search_logs","input":{"query":"service:api status:error"}}]}}"#,
            #"{"type":"result","result":"done"}"#,
        ].joined(separator: "\n")
        #expect(
            ClaudeCodeProvider.toolCalls(in: output) == [
                "Bash: gh run view 1 --log-failed", "datadog · search_logs: service:api status:error",
            ])
    }

    /// Tools Claude Code refused, from the result's `permission_denials`, each once.
    @Test func listsTheDeniedTools() {
        let line =
            #"{"type":"result","result":"x","permission_denials":[{"tool_name":"mcp__datadog__analyze_datadog_logs","tool_use_id":"1","tool_input":{}},{"tool_name":"mcp__datadog__load_datadog_skill"},{"tool_name":"mcp__datadog__analyze_datadog_logs"}]}"#
        #expect(
            ClaudeCodeProvider.deniedTools(in: line) == [
                "mcp__datadog__analyze_datadog_logs", "mcp__datadog__load_datadog_skill",
            ])
        #expect(ClaudeCodeProvider.deniedTools(in: #"{"type":"result","result":"x"}"#).isEmpty)
    }
}
