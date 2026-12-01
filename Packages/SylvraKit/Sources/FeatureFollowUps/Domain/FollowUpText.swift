import Foundation

/// Follow-ups as text: for a coding agent, an issue, a pull request, an agent session and the command line.
/// English, as repositories usually are.
public enum FollowUpText {
    /// Title and body of an issue or pull request, to be edited before it is sent.
    public struct Draft: Hashable, Sendable {
        public var title: String
        public var body: String

        public init(title: String, body: String) {
            self.title = title
            self.body = body
        }
    }

    /// "Gate · SwiftLint", "Foundation", "Prose → gate", "Context".
    public static func label(for followUp: FollowUp) -> String {
        let name =
            switch followUp.priority {
            case .gate: "Gate"
            case .foundation: "Foundation"
            case .proseToGate: "Prose → gate"
            case .context: "Context"
            }
        return followUp.tool.map { "\(name) · \($0)" } ?? name
    }

    public static func evidenceLine(_ evidence: FollowUpEvidence) -> String {
        var line =
            switch evidence.source {
            case .finding: (evidence.severity ?? "finding").uppercased()
            case .pattern: "PATTERN violated"
            case .wholeChange: "WHOLE CHANGE"
            case .slop: "SLOP SIGN"
            case .repository: "REPOSITORY"
            }
        line += " · \(evidence.title)"
        if let location = evidence.location { line += " (\(location))" }
        return line
    }

    /// Markdown for a coding agent (*Copy as prompt*).
    public static func prompt(for followUp: FollowUp, repository: String?) -> String {
        var parts = ["Improve the repository\(repository.map { " \($0)" } ?? "") so this weakness doesn't come back."]
        parts.append(section(followUp))
        parts.append(
            "Keep the change small and focused on this one improvement. Run the check you add or change and fix "
                + "what it reports, or say what is left. Keep AGENTS.md short: details belong in the specs or docs.")
        return parts.joined(separator: "\n\n") + "\n"
    }

    /// An issue describing the follow-up (*Copy as issue*, *Create issue*).
    public static func issue(for followUp: FollowUp, reviewedChange: String?) -> Draft {
        var body = body(of: followUp)
        if let reviewedChange { body += "\n\n_Suggested by an AI review of \(reviewedChange) in Sylvra._" }
        return Draft(title: followUp.title, body: body)
    }

    /// The pull request that carries the built follow-up.
    public static func pullRequest(for followUp: FollowUp, reviewedChange: String?) -> Draft {
        var body = body(of: followUp)
        if let reviewedChange {
            body += "\n\n_Follow-up from the AI review of \(reviewedChange), built in an agent session with Sylvra._"
        }
        return Draft(title: followUp.title, body: body)
    }

    private static func body(of followUp: FollowUp) -> String {
        var parts: [String] = []
        if !followUp.rationale.isEmpty { parts.append("## Why\n\n\(followUp.rationale)") }
        if !followUp.evidence.isEmpty {
            parts.append("## Evidence\n\n" + followUp.evidence.map { "- \(evidenceLine($0))" }.joined(separator: "\n"))
        }
        if !followUp.change.isEmpty { parts.append("## What\n\n\(followUp.change)") }
        if !followUp.files.isEmpty {
            parts.append("## Files\n\n" + followUp.files.map { "- `\($0)`" }.joined(separator: "\n"))
        }
        return parts.joined(separator: "\n\n")
    }

    private static func section(_ followUp: FollowUp) -> String {
        "### \(followUp.title)\n\n**\(label(for: followUp))** · complexity \(followUp.complexity.rawValue)\n\n"
            + body(of: followUp)
    }

    /// How an interactive agent session in the follow-up's worktree starts.
    public enum SessionMode: Sendable {
        /// Make the change right away (*Build PR*).
        case build
        /// Talk it through first; change only when the user says so (*Open AI session*).
        case explore
    }

    public static func sessionPrompt(for followUp: FollowUp, repository: String, mode: SessionMode) -> String {
        let task =
            switch mode {
            case .build:
                "Make this change now. When you are done, summarize what you changed and how you checked it."
            case .explore:
                "Do not change anything yet. First look at the repository and tell me how you would do this and "
                    + "what the alternatives are; I decide how we go on."
            }
        return """
            You are in a fresh worktree of \(repository) on its default branch, made by Sylvra for one improvement \
            to the repository itself. It is separate from any pull request under review.

            \(section(followUp))

            \(task)

            Rules:
            - Only this one improvement; keep the change small.
            - Run the check you add or change (and the repository's existing checks, if they are quick) and fix \
            what they report in the files you touched. If a new rule flags a lot of existing code, stop and ask.
            - Keep AGENTS.md short and crisp: details belong in the specs or docs folder, with a pointer.
            - Do not commit, push or open a pull request: I review the changes in Sylvra, which opens the draft \
            pull request on my click.
            """
    }

    /// The question for the review chat (*Chat about this*).
    public static func chatQuestion(for followUp: FollowUp) -> String {
        """
        The review suggests this follow-up for the repository: "\(followUp.title)" (\(label(for: followUp))).
        \(followUp.rationale)
        Proposed change: \(followUp.change)

        Is this the right way to keep the weakness from coming back? Which other ways are there (another tool or \
        rule, a test, a different place for the context), and what speaks for and against each? Keep it short.
        """
    }

    /// The follow-ups as a Markdown section (command line output, *Copy all*).
    public static func markdown(_ followUps: [FollowUp]) -> String {
        guard !followUps.isEmpty else { return "" }
        return
            (["## Follow-ups for the repository"]
            + [
                "Improvements to the repository itself, so future changes don't show the same weaknesses. "
                    + "Suggestions: nothing was changed."
            ]
            + followUps.map(section)).joined(separator: "\n\n")
    }
}
