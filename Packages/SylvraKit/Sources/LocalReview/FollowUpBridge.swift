import FeatureAIReview
import FeatureFollowUps
import Foundation

/// Bridges the AI review and the follow-ups slice (the app and the `sylvra` tool share it): what a review found
/// as evidence, and the review's agent for the read-only root-cause pass.
extension ReviewEvidence {
    /// - Parameters:
    ///   - change: the pull request or branch, e.g. `acme/billing#12 — Add export`.
    ///   - findings: the findings to count (the app leaves out dismissed ones); default: all.
    public init(_ result: ReviewResult, change: String?, findings: [ReviewFinding]? = nil) {
        self.init(
            change: change,
            findings: (findings ?? result.findings).map {
                Item(
                    title: $0.title, detail: $0.rationale, location: "\($0.path):\($0.startLine)",
                    severity: $0.severity.rawValue)
            },
            violatedPatterns: result.patterns.filter { $0.verdict == .violated }.map {
                Item(
                    title: $0.name, detail: $0.rationale,
                    location: $0.evidence.first.map { "\($0.path):\($0.startLine)" })
            },
            wholeChange: result.overall.map { Item(title: $0.title, detail: $0.rationale) },
            slopSigns: (result.slop?.signs ?? []).map {
                Item(
                    title: $0.title, detail: $0.rationale,
                    location: $0.evidence.first.map { "\($0.path):\($0.startLine)" })
            })
    }
}

/// Runs the root-cause pass with the AI review's agent: a read-only investigation (Read, Grep, Glob; no shell,
/// no MCP servers) with the review's model, effort and language.
public struct AgentFollowUpAnswering: FollowUpAnswering {
    private let provider: any AgentProvider
    private let settings: @Sendable () async -> ReviewSettings

    public init(provider: any AgentProvider, settings: @escaping @Sendable () async -> ReviewSettings) {
        self.provider = provider
        self.settings = settings
    }

    public func answer(prompt: String, schema: String, directory: URL?) async throws -> Data {
        let settings = await settings()
        do {
            return try await provider.investigate(
                InvestigationRequest(
                    prompt: prompt, schema: schema, model: settings.models.first ?? "sonnet",
                    effort: settings.effort, language: settings.agentLanguage, workingDirectory: directory,
                    task: "find out what to improve in a repository after a code review", isIsolated: true
                )
            ).json
        } catch let error as AgentError {
            throw Failure(message: Self.message(for: error))
        }
    }

    struct Failure: LocalizedError {
        let message: String
        var errorDescription: String? { message }
    }

    static func message(for error: AgentError) -> String {
        switch error {
        case .notInstalled(let name): "\(name) is not installed."
        case .failed(let reason): reason.isEmpty ? "The agent failed." : reason
        case .invalidOutput: "The agent's answer could not be read."
        }
    }
}
