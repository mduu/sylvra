import Foundation

/// The review before this one of the same pull request: its findings with what the reviewer made of them, and
/// which lines changed since. A new round learns from it what not to repeat, and its findings on code that hasn't
/// changed since are marked, so small late finds don't keep the to-do list from ever getting empty.
public struct PreviousRound: Sendable, Equatable {
    public struct Item: Sendable, Equatable {
        public let finding: ReviewFinding
        /// `nil`: still to do.
        public let status: FindingStatus?

        public init(finding: ReviewFinding, status: FindingStatus?) {
            self.finding = finding
            self.status = status
        }
    }

    /// The previous round's number (1 for the first review).
    public let number: Int
    public let items: [Item]
    /// Lines (new side) changed since the previous round, by path; `nil` when unknown (e.g. its commit is gone
    /// after a force push). A path missing from a known map is unchanged.
    public let changedLines: [String: Set<Int>]?
    /// The same version was reviewed (the same commit, or no file changed since): a second look, not a new round —
    /// the author had no chance to change anything.
    public let isSameVersion: Bool

    /// Findings listed per shard at most, so a long previous review doesn't crowd out the diff.
    static let maxItems = 60
    /// Settled findings carried from round to round at most.
    static let maxCarried = 200

    /// The previous result's findings with their statuses, and what earlier rounds settled (a finding dismissed
    /// in round 1 and rightly not reported in round 2 must still not come back in round 3).
    public static func items(of result: ReviewResult, statuses: [UUID: FindingStatus]) -> [Item] {
        let current = result.findings.map { Item(finding: $0, status: statuses[$0.id]) }
        let reported = Set(result.findings.map(\.settlingKey))
        let carried = result.settledEarlier
            .filter { !reported.contains($0.finding.settlingKey) }
            .map { Item(finding: $0.finding, status: $0.status) }
        return current + carried
    }

    /// New-side lines a file's patch touches: added lines, and the lines around removed ones (a deletion changes
    /// the code next to it, though it leaves no line of its own).
    public static func touchedLines(_ file: ReviewableFile) -> Set<Int> {
        var touched = file.changedNewLines
        var newLine: Int?
        for line in file.patch.split(separator: "\n", omittingEmptySubsequences: false) {
            if line.hasPrefix("@@") {
                newLine = line.split(separator: " ").first { $0.hasPrefix("+") }
                    .flatMap { Int($0.dropFirst().prefix { $0.isNumber }) }
            } else if let current = newLine {
                switch line.first {
                case "+":
                    newLine = current + 1
                case "-":
                    touched.insert(current)
                    if current > 1 { touched.insert(current - 1) }
                case "\\":
                    break
                default:
                    newLine = current + 1
                }
            }
        }
        return touched
    }

    public init(number: Int, items: [Item], changedLines: [String: Set<Int>]?, isSameVersion: Bool = false) {
        self.number = number
        self.items = items
        self.changedLines = changedLines
        self.isSameVersion = isSameVersion
    }

    /// Whether lines of a file are unchanged since the previous round (`nil`: unknown).
    func isUnchanged(_ path: String, lines: ClosedRange<Int>) -> Bool? {
        guard let changedLines else { return nil }
        guard let changed = changedLines[path] else { return true }
        return !lines.contains { changed.contains($0) }
    }

    /// The new round's result: numbered, its findings marked as on unchanged code or not. A finding the previous
    /// round already had, still open or done but not fixed, is reported again on purpose: never a late find.
    /// What was settled is carried on to the next round.
    func marking(_ result: ReviewResult) -> ReviewResult {
        var marked = result
        marked.round = number + 1
        marked.settledEarlier = Array(
            items.compactMap { item in item.status.map { SettledFinding(finding: item.finding, status: $0) } }
                .prefix(Self.maxCarried))
        marked.findings = result.findings.map { finding in
            var finding = finding
            finding.isOnUnchangedCode =
                isReported(finding) ? false : isUnchanged(finding.path, lines: finding.startLine...finding.endLine)
            return finding
        }
        return marked
    }

    /// The previous round listed it (open or done): same file and title, or — while the file is unchanged, so
    /// line numbers still compare — overlapping lines of the same category. A late small find still open is
    /// asked for again too; it stays one.
    func isReported(_ finding: ReviewFinding) -> Bool {
        let fileUnchanged = changedLines.map { $0[finding.path] == nil } ?? false
        return items.contains { item in
            let earlier = item.finding
            guard item.status != .dismissed, earlier.path == finding.path,
                !(item.status == nil && earlier.isLateSmallFind)
            else { return false }
            return earlier.settlingKey == finding.settlingKey
                || (fileUnchanged && earlier.category == finding.category
                    && earlier.startLine <= finding.endLine && finding.startLine <= earlier.endLine)
        }
    }

    /// The prompt section for a shard's files; `nil` when the previous round said nothing about them and their
    /// changes are unknown.
    func promptSection(for paths: [String]) -> String? {
        let shardPaths = Set(paths)
        // Over the limit, what the reviewer decided goes first: it is what must not come back.
        let items = items.filter { shardPaths.contains($0.finding.path) }
            .sorted { ($0.status == nil ? 1 : 0) < ($1.status == nil ? 1 : 0) }
            .prefix(Self.maxItems)
        guard !items.isEmpty || changedLines != nil else { return nil }
        var section = isSameVersion ? Self.sameVersionIntro : Self.earlierVersionIntro
        if changedLines != nil {
            section += """
                For new findings on code that has not changed since that round, the bar is higher: report them \
                only with severity `major` or `critical`. On changed lines (listed below) review as usual. Never \
                hold back a real bug, security or data-loss problem because of this.

                """
        }
        section += "Mergeability and risk are about the code as it is now, not about how many rounds it took.\n"
        if !items.isEmpty {
            section += "\n### Findings of the previous round\n\n"
            section += "Line numbers are those of the earlier version; the code may have moved since — match by "
            section += "title and content.\n\n"
            section += items.map(Self.line).joined(separator: "\n")
            section += "\n"
        }
        if let changedLines {
            section += "\n### Lines changed since the previous round\n\n"
            section += paths.map { path in
                let lines = changedLines[path].map(Self.ranges) ?? ""
                return "- \(path): \(lines.isEmpty ? "unchanged" : lines)"
            }
            .joined(separator: "\n")
            section += "\n"
        }
        return section
    }

    static let earlierVersionIntro = """
        ## Previous review round

        An earlier version of this pull request was reviewed before. Don't repeat that review: the reviewer has \
        already worked through its findings, listed below with what they made of them.
        - `dismissed`: judged not worth acting on. Don't report it again, also not reworded or split up — only \
        if the code changed so that it became a different, more serious problem.
        - `done`: handled. Report it again only if the code still has the problem, and say so in the rationale.
        - `open`: still to do. Report it again if it still applies, with the same title.

        """

    /// Reviewing the same commit again (another model, more effort) is a second look: nothing was fixed or left
    /// unfixed since, so "still" and "again" would blame the author for a round they never had.
    static let sameVersionIntro = """
        ## Earlier review of this same version

        This exact version of the pull request was reviewed before; the author hasn't changed anything since. \
        This is a second look, not a new round: review it as a first review, and never write that something is \
        still, again or remains a problem, or that the author hasn't addressed it — they had no chance to. The \
        reviewer's decisions on the earlier findings, listed below, still count:
        - `dismissed`: judged not worth acting on. Don't report it again, also not reworded or split up.
        - `done`: handled (e.g. commented on). Report it again only for a reason the reviewer may have missed.
        - `open`: not decided yet. Report it if it applies, with the same title.

        """

    private static func line(_ item: Item) -> String {
        let finding = item.finding
        let status = item.status?.rawValue ?? "open"
        return "- [\(status)] \(finding.path):\(finding.startLine)–\(finding.endLine) "
            + "(\(finding.severity.rawValue), \(finding.category)): \(finding.title)"
    }

    /// `3–5, 9, 12–14`
    static func ranges(_ lines: Set<Int>) -> String {
        var runs: [ClosedRange<Int>] = []
        for line in lines.sorted() {
            if let last = runs.last, line == last.upperBound + 1 {
                runs[runs.count - 1] = last.lowerBound...line
            } else {
                runs.append(line...line)
            }
        }
        return runs.map { $0.count == 1 ? "\($0.lowerBound)" : "\($0.lowerBound)–\($0.upperBound)" }
            .joined(separator: ", ")
    }
}

/// A finding an earlier round had that the reviewer settled (done or dismissed), kept with later results.
public struct SettledFinding: Hashable, Sendable, Codable {
    public let finding: ReviewFinding
    public let status: FindingStatus

    public init(finding: ReviewFinding, status: FindingStatus) {
        self.finding = finding
        self.status = status
    }
}

extension ReviewFinding {
    /// The same point in another round: file and title.
    var settlingKey: String { path + "\n" + title.lowercased() }

    /// A small point (minor, nit) on code that hasn't changed since the previous round: shown collapsed, since
    /// it could have been reported back then.
    public var isLateSmallFind: Bool {
        isOnUnchangedCode == true && severity >= .minor
    }
}
