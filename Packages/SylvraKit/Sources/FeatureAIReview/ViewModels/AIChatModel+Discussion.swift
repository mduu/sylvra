import Foundation
import SylvraCore

/// What the chats discussed: code locations (markers in the diff) and `path:line` references in answers.
extension AIChatModel {
    /// Locations discussed in a PR's chat (for markers in the diff).
    public func discussedLocations(for id: PullRequestID?) -> [CodeLocation] {
        var seen: [CodeLocation] = []
        let all = chatList(for: id).flatMap(\.messages)
        for location in all.compactMap(\.location) where !seen.contains(location) {
            seen.append(location)
        }
        return seen
    }

    /// Chats of the pull request that have messages (the Chat tab's badge).
    public func chatCount(for id: PullRequestID?) -> Int {
        chatList(for: id).count { !$0.messages.isEmpty }
    }

    /// Whether a chat of the pull request asked about this line (path, side and last line).
    public func isDiscussed(_ location: CodeLocation, in id: PullRequestID?) -> Bool {
        guard let id else { return false }
        let chats = chatList(for: id)
        let count = chats.reduce(0) { $0 + $1.messages.count }
        if let cached = discussedCache[id], cached.messages == count {
            return cached.lines.contains(DiscussedLine(location))
        }
        let lines = Set(chats.flatMap(\.messages).compactMap(\.location).map(DiscussedLine.init))
        discussedCache[id] = (count, lines)
        return lines.contains(DiscussedLine(location))
    }

    /// The code location an answer is about: the latest question with code before it.
    public func location(answering message: Message, in id: PullRequestID?) -> CodeLocation? {
        let messages = messages(for: id)
        guard let index = messages.firstIndex(where: { $0.id == message.id }) else { return nil }
        return messages[..<index].last { $0.location != nil }?.location
    }

    /// A `path:line` reference inside an answer.
    public struct CodeReference: Sendable {
        public let range: Range<String.Index>
        public let path: String
        public let line: Int
    }

    /// Finds `path:line` references in a reply so the UI can link them (e.g. `Sources/A.swift:12`).
    public nonisolated static func codeReferences(in text: String) -> [CodeReference] {
        text.matches(of: /([A-Za-z0-9_\-.\/]+\.[A-Za-z0-9]+):(\d+)/).compactMap { match in
            guard let line = Int(match.2) else { return nil }
            return CodeReference(range: match.range, path: String(match.1), line: line)
        }
    }
}
