import FeatureAIReview
import Foundation

/// A local review kept for the next one (`--round <file>`): its result and the reviewed files as they were, so
/// the next round knows what was settled and which lines changed since — the same rounds as a pull request's
/// reviews in the app, for an agent that fixes and reviews again.
public struct LocalRound: Codable, Sendable {
    public var result: ReviewResult
    /// The reviewed files' contents (new side) when they were reviewed, by path.
    public var files: [String: String]

    public init(result: ReviewResult, files: [String: String]) {
        self.result = result
        self.files = files
    }

    /// The saved round, or `nil` when the file doesn't exist yet (the first round).
    public static func load(from url: URL) throws -> LocalRound? {
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        return try JSONDecoder.round.decode(LocalRound.self, from: Data(contentsOf: url))
    }

    public func write(to url: URL) throws {
        try JSONEncoder.round.encode(self).write(to: url, options: .atomic)
    }

    /// What the agent made of a finding of the previous round: fixed it (`done`) or decided against it
    /// (`dismissed`). Matched by file and title, as the reviewers name it again.
    public struct Decision: Codable, Equatable, Sendable {
        public let path: String
        public let title: String
        public let status: FindingStatus

        public init(path: String, title: String, status: FindingStatus) {
            self.path = path
            self.title = title
            self.status = status
        }

        public static func load(from url: URL) throws -> [Decision] {
            try JSONDecoder().decode([Decision].self, from: Data(contentsOf: url))
        }
    }

    /// This round as the previous one of the next review: its findings with the decisions, and the lines changed
    /// since in the files now reviewed (`files`: their contents now). Decisions matching no finding are returned.
    public func previous(
        settling decisions: [Decision], now files: [String: String]
    ) -> (round: PreviousRound, unmatched: [Decision]) {
        var statuses: [UUID: FindingStatus] = [:]
        var unmatched: [Decision] = []
        for decision in decisions {
            let matching = result.findings.filter {
                $0.path == decision.path && $0.title.lowercased() == decision.title.lowercased()
            }
            if matching.isEmpty { unmatched.append(decision) }
            for finding in matching { statuses[finding.id] = decision.status }
        }
        // After agents failed, unchanged code may never have been reviewed: no higher bar for it.
        let changed = result.isIncomplete == true ? nil : changedLines(now: files)
        let round = PreviousRound(
            number: result.round ?? 1, items: PreviousRound.items(of: result, statuses: statuses),
            changedLines: changed, isSameVersion: changed?.values.allSatisfy(\.isEmpty) == true)
        return (round, unmatched)
    }

    /// New-side lines changed since this round, by path; a file it didn't review counts as changed throughout.
    func changedLines(now files: [String: String]) -> [String: Set<Int>] {
        var changed: [String: Set<Int>] = [:]
        for (path, text) in files {
            let lines = Self.changedLines(from: self.files[path], to: text)
            if !lines.isEmpty { changed[path] = lines }
        }
        return changed
    }

    /// Lines of `new` that were added or changed, and the lines around removed ones (1-based).
    static func changedLines(from old: String?, to new: String) -> Set<Int> {
        let newLines = new.split(separator: "\n", omittingEmptySubsequences: false)
        guard let old else { return newLines.isEmpty ? [] : Set(1...newLines.count) }
        let oldLines = old.split(separator: "\n", omittingEmptySubsequences: false)
        let difference = newLines.difference(from: oldLines)
        var removed = Set<Int>()
        var inserted = Set<Int>()
        for change in difference {
            switch change {
            case .remove(let offset, _, _): removed.insert(offset)
            case .insert(let offset, _, _): inserted.insert(offset)
            }
        }
        // Walk both sides: unchanged lines match in order, so a removal sits between two new-side lines.
        var touched = Set<Int>()
        var oldIndex = 0
        var newIndex = 0
        while oldIndex < oldLines.count || newIndex < newLines.count {
            if removed.contains(oldIndex) {
                touched.formUnion([newIndex, newIndex + 1])
                oldIndex += 1
            } else if inserted.contains(newIndex) {
                touched.insert(newIndex + 1)
                newIndex += 1
            } else {
                oldIndex += 1
                newIndex += 1
            }
        }
        return touched.filter { (1...max(newLines.count, 1)).contains($0) }
    }
}

extension JSONEncoder {
    fileprivate static var round: JSONEncoder {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        return encoder
    }
}

extension JSONDecoder {
    fileprivate static var round: JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }
}
