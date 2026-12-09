import Foundation

/// Changed logic as a UML sequence diagram: the parts involved (participants, left to right) and the messages
/// between them in the order they happen. Removed and added messages are listed where they were or are, so the
/// diagram can move from the old order to the new one.
public struct SequenceDiagram: Identifiable, Hashable, Sendable, Codable {
    public struct Participant: Identifiable, Hashable, Sendable, Codable {
        public let id: String
        public let label: String
        public let kind: FlowDiagram.NodeKind
        public let change: ElementChange
        public var location: CodeLocationText?

        public init(
            id: String, label: String, kind: FlowDiagram.NodeKind = .component, change: ElementChange = .unchanged,
            location: CodeLocationText? = nil
        ) {
            self.id = id
            self.label = label
            self.kind = kind
            self.change = change
            self.location = location
        }
    }

    public enum MessageKind: String, Codable, Sendable {
        /// A synchronous call (filled arrowhead).
        case call
        /// The answer to a call (dashed, open arrowhead).
        case reply
        /// Sent without waiting: an event, a message, a task (open arrowhead).
        case async
    }

    public struct Message: Hashable, Sendable, Codable {
        public let from: String
        public let to: String
        public let label: String
        public let kind: MessageKind
        public let change: ElementChange
        /// A few words on what changed (shown in the tooltip).
        public var detail: String?
        public var location: CodeLocationText?

        public init(
            from: String, to: String, label: String, kind: MessageKind = .call, change: ElementChange = .unchanged,
            detail: String? = nil, location: CodeLocationText? = nil
        ) {
            self.from = from
            self.to = to
            self.label = label
            self.kind = kind
            self.change = change
            self.detail = detail
            self.location = location
        }

        public var isSelfCall: Bool { from == to }
    }

    public var id: String { title }
    public let title: String
    /// How the logic differs from before, in one sentence.
    public let summary: String
    public let participants: [Participant]
    public let messages: [Message]

    public init(title: String, summary: String = "", participants: [Participant], messages: [Message]) {
        self.title = title
        self.summary = summary
        self.participants = participants
        self.messages = messages
    }

    /// Each message's row before the change, after it, and with both (`nil`: not on that side).
    public struct Rows: Equatable, Sendable {
        public let before: [Int?]
        public let after: [Int?]
        public var beforeCount: Int { before.compactMap { $0 }.count }
        public var afterCount: Int { after.compactMap { $0 }.count }
    }

    public var rows: Rows {
        var before: [Int?] = []
        var after: [Int?] = []
        var beforeCount = 0
        var afterCount = 0
        for message in messages {
            if message.change == .added {
                before.append(nil)
            } else {
                before.append(beforeCount)
                beforeCount += 1
            }
            if message.change == .removed {
                after.append(nil)
            } else {
                after.append(afterCount)
                afterCount += 1
            }
        }
        return Rows(before: before, after: after)
    }

    /// Where a message is drawn between before (`0`) and after (`1`): it slides from its old row to its new one; a
    /// message only on one side stays at its row there. `nil`: both sides at once, every message in its own row.
    public func row(of index: Int, at blend: Double?, rows: Rows) -> Double {
        guard let blend else { return Double(index) }
        let from = rows.before[index] ?? rows.after[index] ?? index
        let to = rows.after[index] ?? rows.before[index] ?? index
        let clamped = min(max(blend, 0), 1)
        return Double(from) + (Double(to) - Double(from)) * clamped
    }

    /// How many rows the diagram has at that point (it grows or shrinks between before and after).
    public func rowCount(at blend: Double?, rows: Rows) -> Double {
        guard let blend else { return Double(messages.count) }
        let clamped = min(max(blend, 0), 1)
        return Double(rows.beforeCount) + (Double(rows.afterCount) - Double(rows.beforeCount)) * clamped
    }
}

extension ChangeVisuals {
    /// An agent's sequence, checked: participants with unique ids, messages between known participants, at least
    /// two messages and something that changed.
    static func sequence(
        _ raw: AgentReviewOutput.Visuals.Sequence, location: (String?, Int?) -> CodeLocationText?
    ) -> SequenceDiagram? {
        var seen = Set<String>()
        let participants = raw.participants.compactMap { participant -> SequenceDiagram.Participant? in
            let label = participant.label.trimmingCharacters(in: .whitespaces)
            guard !participant.id.isEmpty, !label.isEmpty, seen.insert(participant.id).inserted else { return nil }
            return SequenceDiagram.Participant(
                id: participant.id, label: label,
                kind: participant.kind.flatMap(FlowDiagram.NodeKind.init(rawValue:)) ?? .component,
                change: ElementChange(raw: participant.change), location: location(participant.path, participant.line))
        }.prefix(maxParticipants)
        let ids = Set(participants.map(\.id))
        let messages = raw.messages.compactMap { message -> SequenceDiagram.Message? in
            let label = message.label.trimmingCharacters(in: .whitespaces)
            guard ids.contains(message.from), ids.contains(message.to), !label.isEmpty else { return nil }
            return SequenceDiagram.Message(
                from: message.from, to: message.to, label: label,
                kind: message.kind.flatMap(SequenceDiagram.MessageKind.init(rawValue:)) ?? .call,
                change: ElementChange(raw: message.change),
                detail: message.detail.flatMap { $0.trimmingCharacters(in: .whitespaces).isEmpty ? nil : $0 },
                location: location(message.path, message.line))
        }.prefix(maxMessages)
        let title = raw.title.trimmingCharacters(in: .whitespaces)
        guard !title.isEmpty, !participants.isEmpty, messages.count >= 2,
            messages.contains(where: { $0.change != .unchanged })
                || participants.contains(where: { $0.change != .unchanged })
        else { return nil }
        return SequenceDiagram(
            title: title, summary: raw.summary ?? "", participants: Array(participants), messages: Array(messages))
    }
}
