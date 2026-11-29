import Foundation

/// What Sylvra remembers about one follow-up of a repository, across reviews.
public struct FollowUpRecord: Codable, Hashable, Sendable {
    public enum State: String, Codable, Sendable {
        /// Suggested, nothing done yet.
        case proposed
        /// The user doesn't want it: never suggested again (until restored).
        case dismissed
        /// A pull request with the change is open.
        case pullRequest
        /// An issue describing it was created.
        case issue
        /// Its pull request was merged.
        case merged
    }

    public var title: String
    public var state: State
    /// The pull request or issue that carries it.
    public var number: Int?
    public var url: URL?
    /// The changes whose review led to it (`owner/repo#number`), each once: the evidence counter.
    public var seenIn: [String]
    public var firstSeen: Date
    public var lastSeen: Date

    public init(
        title: String, state: State = .proposed, number: Int? = nil, url: URL? = nil, seenIn: [String] = [],
        firstSeen: Date = .now, lastSeen: Date = .now
    ) {
        self.title = title
        self.state = state
        self.number = number
        self.url = url
        self.seenIn = seenIn
        self.firstSeen = firstSeen
        self.lastSeen = lastSeen
    }
}

/// The follow-ups of one repository Sylvra knows: what was suggested, dismissed, built — and how often the same
/// weakness showed up. Kept on this Mac only (see specs/followups.md §5).
public struct FollowUpMemory: Codable, Hashable, Sendable {
    public private(set) var records: [String: FollowUpRecord]

    public init(records: [String: FollowUpRecord] = [:]) {
        self.records = records
    }

    public subscript(id: String) -> FollowUpRecord? { records[id] }

    public func state(of id: String) -> FollowUpRecord.State { records[id]?.state ?? .proposed }

    /// In how many reviewed changes the weakness behind `id` showed up.
    public func seenCount(_ id: String) -> Int { records[id]?.seenIn.count ?? 0 }

    public var dismissed: [String] { records.filter { $0.value.state == .dismissed }.map(\.key).sorted() }

    /// Notes that a review of `change` led to these follow-ups (again). The state is kept.
    public mutating func note(_ followUps: [FollowUp], change: String?, now: Date = .now) {
        for followUp in followUps {
            var record = records[followUp.id] ?? FollowUpRecord(title: followUp.title, firstSeen: now)
            record.title = followUp.title
            record.lastSeen = now
            if let change, !record.seenIn.contains(change) { record.seenIn.append(change) }
            records[followUp.id] = record
        }
    }

    public mutating func setState(
        _ state: FollowUpRecord.State, for followUp: FollowUp, number: Int? = nil, url: URL? = nil, now: Date = .now
    ) {
        var record = records[followUp.id] ?? FollowUpRecord(title: followUp.title, firstSeen: now, lastSeen: now)
        record.state = state
        record.number = number
        record.url = url
        records[followUp.id] = record
    }

    /// Updates a follow-up whose pull request was merged or closed on GitHub (`nil`: still open, or unknown).
    public mutating func resolvePullRequest(of id: String, merged: Bool?) {
        guard var record = records[id], record.state == .pullRequest, let merged else { return }
        // Closed without merging: the weakness is still there, so it may be suggested again.
        record.state = merged ? .merged : .proposed
        if !merged {
            record.number = nil
            record.url = nil
        }
        records[id] = record
    }

    /// What the agent should know: one line per known follow-up with its key and state.
    public func promptLines() -> [String] {
        records.sorted { $0.key < $1.key }.map { id, record in
            let key = id.split(separator: ":", maxSplits: 1).last.map(String.init) ?? id
            let state =
                switch record.state {
                case .proposed: "suggested before"
                case .dismissed: "dismissed by the user: do not suggest again"
                case .pullRequest: "a pull request is open: do not suggest again"
                case .issue: "an issue is open: do not suggest again"
                case .merged: "done"
                }
            return "- key `\(key)`: \(record.title) (\(state))"
        }
    }
}
