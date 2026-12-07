import Foundation

/// The review's rating and knowledge as a pull request comment, quick to take in: the four indicators, the
/// summary and what to remember stay visible, the reasons are folded. Posted only on the reviewer's click, or on
/// their own pull requests when they chose so; a later review updates the same comment (found by `marker`).
public enum AIReviewRatingComment {
    /// Hidden in the rendered comment; finds Sylvra's earlier rating comment to update instead of adding one.
    public static let marker = "<!-- sylvra:ai-review-rating -->"

    /// The comment, or `nil` when the review rated nothing (a review from before the ratings).
    public static func markdown(_ result: ReviewResult, models: [String] = []) -> String? {
        guard result.mergeability != nil || result.risk != nil || result.slop != nil || result.knowledge != nil
        else { return nil }
        var parts = [marker, heading(result.mergeability?.level, commit: result.headSHA)]
        parts.append(table(result))
        let summary = result.summary.trimmingCharacters(in: .whitespacesAndNewlines)
        if !summary.isEmpty { parts.append(summary.split(separator: "\n").map { "> \($0)" }.joined(separator: "\n")) }
        if let knowledge = result.knowledge.flatMap(knowledgeSection) { parts.append(knowledge) }
        if let reasons = reasons(result) { parts.append(reasons) }
        parts.append(footer(models))
        return parts.joined(separator: "\n\n") + "\n"
    }

    /// `### ✨ Sylvra AI review · 🟢 Good · a1b2c3d`: the commit tells the reviewer whether it is still current.
    private static func heading(_ level: Mergeability?, commit: String?) -> String {
        var heading = "### ✨ Sylvra AI review"
        if let level { heading += " · \(level.emoji) \(level.label.capitalizedFirst)" }
        if let commit, !commit.isEmpty { heading += " · `\(commit.prefix(7))`" }
        return heading
    }

    private static func table(_ result: ReviewResult) -> String {
        let rows = [
            row(result.mergeability?.level.emoji, "Overall", result.mergeability?.level.label),
            row(result.risk?.level.emoji, "Risk", result.risk?.level.rawValue),
            row(result.slop?.level.emoji, "Slop", result.slop?.level.rawValue),
            row(result.knowledge?.level.emoji, "Knowledge", result.knowledge?.level.commentLabel),
        ]
        return (["| | Indicator | Rating |", "|---|---|---|"] + rows).joined(separator: "\n")
    }

    private static func row(_ emoji: String?, _ name: String, _ rating: String?) -> String {
        "| \(emoji ?? "⚪") | **\(name)** | \(rating?.capitalizedFirst ?? "Not rated") |"
    }

    /// What to remember, one short line each, marked domain or technical; `nil` for a routine change (the table
    /// already says so).
    private static func knowledgeSection(_ knowledge: KnowledgeAssessment) -> String? {
        guard knowledge.level != .routine, !knowledge.takeaways.isEmpty else { return nil }
        let lines = knowledge.takeaways.map { takeaway in
            switch takeaway.kind {
            case .domain: "- 🏛️ \(takeaway.text)"
            case .technical: "- ⚙️ \(takeaway.text)"
            case nil: "- \(takeaway.text)"
            }
        }
        return (["**💡 Worth remembering**"] + lines).joined(separator: "\n")
    }

    /// Why: the reasons of the overall rating and the risk, the signs of unreviewed code — folded.
    private static func reasons(_ result: ReviewResult) -> String? {
        var sections: [String] = []
        if let mergeability = result.mergeability, !mergeability.reasons.isEmpty {
            sections.append(list("**Overall** — \(mergeability.level.label)", mergeability.reasons))
        }
        if let risk = result.risk, !risk.reasons.isEmpty {
            sections.append(list("**Risk** — \(risk.level.rawValue)", risk.reasons))
        }
        if let slop = result.slop, !slop.signs.isEmpty {
            let signs = slop.signs.map { sign in
                var line = sign.title
                if !sign.rationale.isEmpty { line += " — \(sign.rationale)" }
                let places = sign.evidence.map { "`\($0.path)`" }
                if !places.isEmpty { line += " (\(places.joined(separator: ", ")))" }
                return line
            }
            sections.append(list("**Slop** — \(slop.level.rawValue)", signs))
        }
        guard !sections.isEmpty else { return nil }
        // GitHub renders Markdown inside `<details>` only after a blank line.
        return (["<details><summary>Why these ratings</summary>"] + sections + ["</details>"])
            .joined(separator: "\n\n")
    }

    private static func footer(_ models: [String]) -> String {
        let by = models.isEmpty ? "" : " by \(models.map(\.capitalized).joined(separator: " + "))"
        return "<sub>Rated\(by) with [Sylvra](https://github.com/mduu/sylvra)'s AI review — "
            + "a suggestion from AI agents, not a human verdict.</sub>"
    }

    private static func list(_ title: String, _ items: [String]) -> String {
        ([title] + items.map { "- \($0)" }).joined(separator: "\n")
    }
}

extension Mergeability {
    /// The color of the app's chip, for text that can't show colors.
    var emoji: String {
        switch self {
        case .excellent: "⭐"
        case .good: "🟢"
        case .acceptable: "🟠"
        case .notMergeable: "🔴"
        }
    }
}

extension RiskLevel {
    var emoji: String {
        switch self {
        case .low: "🟢"
        case .medium: "🟠"
        case .high: "🔴"
        }
    }
}

extension SlopLevel {
    var emoji: String {
        switch self {
        case .none: "🟢"
        case .some: "🟠"
        case .many: "🔴"
        }
    }
}

extension KnowledgeLevel {
    var emoji: String {
        switch self {
        case .notable: "💡"
        case .minor: "🔹"
        case .routine: "⚪"
        }
    }

    var commentLabel: String {
        switch self {
        case .notable: "notable"
        case .minor: "minor"
        case .routine: "none"
        }
    }
}

extension String {
    fileprivate var capitalizedFirst: String { prefix(1).uppercased() + dropFirst() }
}
