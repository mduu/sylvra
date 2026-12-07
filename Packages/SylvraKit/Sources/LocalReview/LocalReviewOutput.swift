import FeatureAIReview
import FeatureFollowUps
import Foundation

/// The result of `sylvra review` as Markdown (people and coding agents) or JSON (scripts).
public enum LocalReviewOutput {
    public static func render(_ report: LocalReviewReport, format: LocalReviewOptions.Format) throws -> String {
        switch format {
        case .markdown: markdown(report)
        case .json: try json(report)
        }
    }

    public static func markdown(_ report: LocalReviewReport) -> String {
        let changes = report.changes
        let scope = changes.includesUncommitted ? "commits, uncommitted and new files" : "commits only"
        var parts = [
            "# Sylvra AI review: \(changes.branch ?? "HEAD") against \(changes.base)",
            """
            Reviewed \(report.fileCount) file(s) (\(scope)) with \(report.settings.models.joined(separator: " + ")), \
            effort \(report.settings.effortSummary). Findings are suggestions from AI agents: check each against the code \
            before changing anything.
            """,
        ]
        guard let result = report.result else {
            parts.append("No changes to review against \(changes.base).")
            return parts.joined(separator: "\n\n") + "\n"
        }
        if let round = result.round, round > 1 {
            parts.append(
                "Round \(round): the reviewers knew round \(round - 1) — what was settled there isn't reported "
                    + "again.")
        }
        if let readiness = report.readiness { parts.append(readinessSection(readiness)) }
        if !result.summary.isEmpty || result.risk != nil || result.mergeability != nil {
            parts.append(
                AIReviewClipboard.summary(
                    result.summary, risk: result.risk, mergeability: result.mergeability, slop: result.slop,
                    knowledge: result.knowledge, readingOrder: result.readingOrder))
        }
        if !result.hints.isEmpty { parts.append(AIReviewClipboard.hints(result.hints)) }
        if result.findings.isEmpty, result.overall.isEmpty {
            parts.append("## AI review findings\n\nNo findings.")
        } else {
            parts.append(AIReviewClipboard.findings(sorted(result.findings), overall: result.overall))
        }
        if !result.patterns.isEmpty { parts.append(AIReviewClipboard.patterns(result.patterns)) }
        if !report.followUps.isEmpty { parts.append(FollowUpText.markdown(report.followUps)) }
        if !report.failures.isEmpty {
            parts.append(
                "## Agents that failed\n\nTheir part is missing from this review.\n"
                    + report.failures.map { "- \($0)" }.joined(separator: "\n"))
        }
        return parts.joined(separator: "\n\n") + "\n"
    }

    /// Whether the change meets the bar for posting its rating — first, so the agent knows whether to offer it.
    static func readinessSection(_ readiness: PostReadiness) -> String {
        let bar = "\(readiness.bar.label.lowercased()) bar: \(readiness.bar.requirements.lowercasedFirst)"
        guard !readiness.isReady else {
            return "## Ready to post\n\n✅ Meets the \(bar). The rating can be posted to the pull request."
        }
        return "## Ready to post\n\n⛔ Not yet: below the \(bar). Keep working before posting the rating:\n"
            + readiness.gaps.map { "- \($0)" }.joined(separator: "\n")
    }

    /// The rating and knowledge as a pull request comment (`nil`: nothing rated), the same as the app posts.
    public static func ratingComment(_ report: LocalReviewReport) -> String? {
        report.result.flatMap { AIReviewRatingComment.markdown($0, models: report.settings.models) }
    }

    /// Most severe first, then by file and line.
    static func sorted(_ findings: [ReviewFinding]) -> [ReviewFinding] {
        findings.sorted { ($0.severity, $0.path, $0.startLine) < ($1.severity, $1.path, $1.startLine) }
    }

    public static func json(_ report: LocalReviewReport) throws -> String {
        let document = Document(
            base: report.changes.base, branch: report.changes.branch,
            includesUncommitted: report.changes.includesUncommitted, files: report.fileCount,
            settings: .init(
                models: report.settings.models, effort: report.settings.effortSummary,
                efforts: Dictionary(
                    uniqueKeysWithValues: report.settings.models.map { ($0, report.settings.effort(for: $0)) }),
                agents: report.settings.maxParallelAgents, language: report.settings.agentLanguage),
            readiness: report.readiness.map {
                .init(bar: $0.bar.rawValue, ready: $0.isReady, gaps: $0.gaps)
            },
            result: report.result, failures: report.failures, followUps: report.followUps)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        encoder.dateEncodingStrategy = .iso8601
        return String(decoding: try encoder.encode(document), as: UTF8.self) + "\n"
    }

    private struct Document: Encodable {
        struct Settings: Encodable {
            let models: [String]
            /// `high`, or `opus high + fable medium`.
            let effort: String
            /// Each model's effort.
            let efforts: [String: String]
            let agents: Int
            let language: String
        }
        let base: String
        let branch: String?
        let includesUncommitted: Bool
        let files: Int
        let settings: Settings
        struct Readiness: Encodable {
            let bar: String
            let ready: Bool
            let gaps: [String]
        }
        let readiness: Readiness?
        let result: ReviewResult?
        let failures: [String]
        let followUps: [FollowUp]
    }

}

extension String {
    fileprivate var lowercasedFirst: String { prefix(1).lowercased() + dropFirst() }
}
