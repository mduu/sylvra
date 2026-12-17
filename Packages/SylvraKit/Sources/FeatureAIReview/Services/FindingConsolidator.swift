import Foundation
import Platform
import SylvraCore

/// After a review with several models: one more agent call groups findings and whole-PR points that describe
/// the same problem in other words, another language or at another line (the merger's heuristic only catches
/// close wording). Each group becomes one finding with all sources; the models' summaries become one short
/// summary. When several agents each suggested a reading order (shards, models), the same call puts them into
/// one along the change's flow, and takeaways several agents said in other words become one. On any failure
/// the result stays as it is.
public struct FindingConsolidator: Sendable {
    private let provider: any AgentProvider
    private let model: String
    private static let logger = SylvraLog.logger("ai-review")

    /// Fable groups the findings: it weighs which reports are the same problem, and their risk, best.
    public init(provider: any AgentProvider, model: String = "fable") {
        self.provider = provider
        self.model = model
    }

    /// Whether a consolidation can change anything.
    public static func isWorthwhile(_ result: ReviewResult) -> Bool {
        result.findings.count > 1 || result.overall.count > 1
    }

    /// Whether several agents' reading orders need to be put into one: each shard ordered only its own files,
    /// and models may disagree.
    static func needsReadingOrder(_ result: ReviewResult, outputs: [AgentReviewOutput]) -> Bool {
        result.readingOrder.count > 2 && outputs.count { !($0.readingOrder ?? []).isEmpty } > 1
    }

    /// The consolidated result; its `tokens` are those of the consolidation call (`nil` when none was made).
    /// `summaries`: each agent's summary, combined into one (none or one: the summary stays).
    /// `groupsFindings`: several models ran, so findings may repeat. `ordersReading`: see `needsReadingOrder`.
    /// `groupsTakeaways`: several agents said what to remember, maybe the same in other words.
    public func consolidate(
        _ result: ReviewResult, summaries: [String] = [], language: String, groupsFindings: Bool = true,
        ordersReading: Bool = false, groupsTakeaways: Bool = false
    ) async -> ReviewResult {
        let summaries = groupsFindings ? Self.distinct(summaries) : []
        let groupsFindings = groupsFindings && (Self.isWorthwhile(result) || summaries.count > 1)
        let groupsTakeaways = groupsTakeaways && (result.knowledge?.takeaways.count ?? 0) > 1
        guard groupsFindings || ordersReading || groupsTakeaways else { return result }
        do {
            let message = Self.prompt(
                for: result, summaries: summaries, language: language, groupsFindings: groupsFindings,
                ordersReading: ordersReading, groupsTakeaways: groupsTakeaways)
            let reply = try await provider.chat(
                ChatRequest(
                    message: message, sessionID: nil, model: model, effort: "low", language: language,
                    workingDirectory: nil))
            guard let groups = Self.groups(in: reply.text) else {
                Self.logger.error("Consolidating findings: no groups in the answer")
                var unchanged = result
                unchanged.tokens = reply.tokens
                return unchanged
            }
            var consolidated = Self.apply(groups, to: result)
            consolidated.tokens = reply.tokens
            return consolidated
        } catch {
            Self.logger.error("Consolidating findings failed: \(String(describing: error), privacy: .public)")
            return result
        }
    }

    // MARK: Prompt and answer

    struct Groups: Decodable, Equatable {
        var findings: [[Int]]?
        var overall: [[Int]]?
        /// The models' summaries in one.
        var summary: String?
        /// The merged reading order's indices in the new order.
        var readingOrder: [Int]?
        /// Takeaways that say the same.
        var takeaways: [[Int]]?
    }

    static func distinct(_ summaries: [String]) -> [String] {
        var seen: [String] = []
        for summary in summaries.map({ $0.trimmingCharacters(in: .whitespacesAndNewlines) })
        where !summary.isEmpty && !seen.contains(summary) {
            seen.append(summary)
        }
        return seen
    }

    static func prompt(
        for result: ReviewResult, summaries: [String] = [], language: String = "English", groupsFindings: Bool = true,
        ordersReading: Bool = false, groupsTakeaways: Bool = false
    ) -> String {
        var tasks: [String] = []
        var example: [String] = []
        if groupsFindings {
            tasks.append(groupingTask(for: result))
            example.append(#""findings": [[0, 3]], "overall": [[1, 2]]"#)
        }
        if groupsFindings && summaries.count > 1 {
            tasks.append(
                """
                Also combine the reviewers' summaries below into one `summary` in \(language): two or three short \
                sentences on what the change does and why, and what matters most for merging it. Keep everything \
                essential; drop repetition, file lists and praise. \(AIWritingStyle.rules(language: language))

                Summaries:
                \(summaries.map { "- " + $0.replacingOccurrences(of: "\n", with: " ") }.joined(separator: "\n"))
                """)
            example.append(#""summary": "…""#)
        }
        if ordersReading {
            tasks.append(readingOrderTask(for: result))
            example.append(#""readingOrder": [2, 0, 1]"#)
        }
        if groupsTakeaways, let knowledge = result.knowledge {
            tasks.append(takeawaysTask(knowledge.takeaways))
            example.append(#""takeaways": [[0, 2]]"#)
        }
        let form = """
            Reply with JSON only, no prose and no code fence, in this form:
            {\(example.joined(separator: ", "))}
            """
        return ([tasks[0], form] + tasks.dropFirst()).joined(separator: "\n\n")
    }

    private static func groupingTask(for result: ReviewResult) -> String {
        let findings = result.findings.enumerated().map { index, finding in
            "[\(index)] \(finding.path):\(finding.startLine)-\(finding.endLine) · \(finding.category) · "
                + "\(finding.title) — \(finding.rationale.prefix(300))"
        }
        let overall = result.overall.enumerated().map { index, point in
            "[\(index)] \(point.kind.rawValue) · \(point.title) — \(point.rationale.prefix(300))"
        }
        return """
            Several AI models reviewed the same pull request independently. Below are their merged findings. \
            Group the entries that describe the same underlying problem (the same root cause and the same fix), \
            even when worded differently, written in different languages or placed a few lines apart. Entries \
            about different problems stay separate, even on the same line. When unsure, do not group. List only \
            groups with two or more entries; use [] when nothing belongs together.

            Findings:
            \(findings.isEmpty ? "(none)" : findings.joined(separator: "\n"))

            Whole-pull-request points:
            \(overall.isEmpty ? "(none)" : overall.joined(separator: "\n"))
            """
    }

    /// What to remember, as several agents put it: the same fact twice must not be shown twice.
    private static func takeawaysTask(_ takeaways: [Takeaway]) -> String {
        let lines = takeaways.enumerated().map { index, takeaway in
            "[\(index)] \(takeaway.kind?.rawValue ?? "other") · \(takeaway.text)"
        }
        return """
            Several AI reviewers each wrote down what is worth remembering about this change. Group the \
            `takeaways` that state the same fact, rule or decision, even when worded differently, in another \
            language or one more general than the other. Different facts stay separate. List only groups with two \
            or more entries; use [] when all differ.

            Takeaways:
            \(lines.joined(separator: "\n"))
            """
    }

    /// The agents' orders, concatenated: each covers part of the files (a shard) or is one model's view.
    private static func readingOrderTask(for result: ReviewResult) -> String {
        let steps = result.readingOrder.enumerated().map { index, step in
            "[\(index)] \(step.path) — \(step.reason)\(step.isRisky ? " (risky)" : "")"
        }
        return """
            Several AI reviewers each suggested a reading order for part of this pull request's files. Put them \
            into one `readingOrder`: the order a reviewer should read the files in to follow the change. Follow \
            the program flow: start where the change is triggered (UI, API endpoint, job, command, event) and go \
            on to what it calls. Where data is at the heart of the change, follow the data flow instead: where it \
            comes in, how it is transformed, where it is stored or sent. New types and contracts come before \
            their first use; tests, configuration and mechanical changes last. Risky files stay where the flow \
            puts them. List every number below exactly once.

            What the change does: \(result.summary.prefix(1_000).replacingOccurrences(of: "\n", with: " "))

            Files with the reviewers' reasons:
            \(steps.joined(separator: "\n"))
            """
    }

    /// The JSON object in the answer (also inside a code fence or after a sentence).
    static func groups(in text: String) -> Groups? {
        guard let start = text.firstIndex(of: "{"), let end = text.lastIndex(of: "}"), start < end else { return nil }
        return try? JSONDecoder().decode(Groups.self, from: Data(text[start...end].utf8))
    }

    // MARK: Applying groups

    /// Merges each valid group: findings only within one file (a merged finding has one place in the diff),
    /// every index at most once; invalid indices are ignored.
    static func apply(_ groups: Groups, to result: ReviewResult) -> ReviewResult {
        var merged = result
        merged.findings = mergeFindings(result.findings, groups: groups.findings ?? [])
        merged.overall = mergeOverall(result.overall, groups: groups.overall ?? [])
        if let summary = groups.summary?.trimmingCharacters(in: .whitespacesAndNewlines), !summary.isEmpty {
            merged.summary = summary
        }
        if let order = groups.readingOrder {
            merged.readingOrder = reorder(result.readingOrder, by: order)
        }
        if let takeaways = groups.takeaways, let knowledge = result.knowledge {
            merged.knowledge?.takeaways = mergeTakeaways(knowledge.takeaways, groups: takeaways)
        }
        return merged
    }

    /// The steps in the given order; invalid and repeated indices are ignored, steps left out keep their place
    /// after the others.
    static func reorder(_ steps: [ReadingStep], by order: [Int]) -> [ReadingStep] {
        var seen = Set<Int>()
        let picked = order.filter { steps.indices.contains($0) && seen.insert($0).inserted }
        return picked.map { steps[$0] } + steps.indices.filter { !seen.contains($0) }.map { steps[$0] }
    }

    private static func mergeFindings(_ findings: [ReviewFinding], groups: [[Int]]) -> [ReviewFinding] {
        var used = Set<Int>()
        var replacements: [Int: ReviewFinding] = [:]
        for group in validGroups(groups, count: findings.count, used: &used) {
            let members = group.map { findings[$0] }
            guard Set(members.map(\.path)).count == 1 else {
                used.subtract(group)
                continue
            }
            // The most severe wording leads; the others add their sources and ratings (see `adoptRatings`).
            guard let leadIndex = group.min(by: { findings[$0].severity.rank < findings[$1].severity.rank }) else {
                continue
            }
            var lead = findings[leadIndex]
            for (index, member) in zip(group, members) where index != leadIndex {
                lead.adoptRatings(of: member)
                for source in member.sources where !lead.sources.contains(source) { lead.sources.append(source) }
            }
            replacements[leadIndex] = lead
        }
        return findings.indices.compactMap { index in
            if let replacement = replacements[index] { return replacement }
            return used.contains(index) ? nil : findings[index]
        }
    }

    /// One takeaway per group: the first, from the agent that rated the change highest (the merger's order).
    private static func mergeTakeaways(_ takeaways: [Takeaway], groups: [[Int]]) -> [Takeaway] {
        var used = Set<Int>()
        let firsts = Set(validGroups(groups, count: takeaways.count, used: &used).compactMap(\.first))
        return takeaways.indices.compactMap { index in
            firsts.contains(index) || !used.contains(index) ? takeaways[index] : nil
        }
    }

    private static func mergeOverall(_ points: [OverallFinding], groups: [[Int]]) -> [OverallFinding] {
        var used = Set<Int>()
        let firsts = Set(validGroups(groups, count: points.count, used: &used).compactMap(\.first))
        return points.indices.compactMap { index in
            firsts.contains(index) || !used.contains(index) ? points[index] : nil
        }
    }

    /// Sorted groups of two or more existing, not yet used indices.
    private static func validGroups(_ groups: [[Int]], count: Int, used: inout Set<Int>) -> [[Int]] {
        groups.compactMap { group in
            let members = Array(Set(group)).filter { (0..<count).contains($0) && !used.contains($0) }.sorted()
            guard members.count > 1 else { return nil }
            used.formUnion(members)
            return members
        }
    }
}
