import Foundation
import SylvraCore

/// Which pull requests a list searches on GitHub: open ones (the default), closed and merged ones, or all.
public enum PullRequestStateFilter: String, CaseIterable, Identifiable, Sendable {
    case open
    case closed
    case all

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .open: String(localized: "Open")
        case .closed: String(localized: "Closed & merged")
        case .all: String(localized: "All states")
        }
    }

    public var systemImage: String {
        switch self {
        case .open: "circle"
        case .closed: "checkmark.circle"
        case .all: "circle.dashed"
        }
    }

    /// The GitHub search qualifier (`nil` for all states).
    var qualifier: String? {
        switch self {
        case .open: "is:open"
        case .closed: "is:closed"
        case .all: nil
        }
    }
}

/// A search for pull requests on GitHub: in some repositories, in a state, matching a text.
public struct PullRequestQuery: Equatable, Sendable {
    /// Where to search; empty: the pull requests the user is involved in, in all repositories.
    public var repositories: [InboxRepository]
    /// GitHub search text (title, body, `author:x` …); empty for all.
    public var text: String
    public var state: PullRequestStateFilter
    /// Hidden authors, left out on the server so pages stay full.
    public var excludedAuthors: [String]

    public init(
        repositories: [InboxRepository], text: String = "", state: PullRequestStateFilter = .open,
        excludedAuthors: [String] = []
    ) {
        self.repositories = repositories
        self.text = text.trimmingCharacters(in: .whitespaces)
        self.state = state
        self.excludedAuthors = excludedAuthors
    }

    /// The pull requests the text names directly (a number, `owner/repo#123` or a link), to be looked up instead
    /// of searched: GitHub's search doesn't match numbers reliably. Empty when the text names none.
    public var namedPullRequests: [PullRequestID] {
        switch PullRequestReference(text) {
        case .pullRequest(let id): [id]
        case .number(let number):
            repositories.map { PullRequestID(owner: $0.owner, repository: $0.name, number: number) }
        case nil: PullRequestReference.links(in: text)
        }
    }

    /// The GitHub search query, below GitHub's limit of 256 characters: the repositories when they fit, else
    /// their owners (more than asked for, never less); hidden authors while there is room.
    var searchQuery: String {
        var query = (["is:pr", state.qualifier, "archived:false", "sort:updated-desc"].compactMap { $0 })
            .joined(separator: " ")
        let repositories = self.repositories.map { "repo:\($0.fullName)" }.joined(separator: " ")
        let owners = Array(Set(self.repositories.map { "user:\($0.owner)" })).sorted().joined(separator: " ")
        if self.repositories.isEmpty {
            query += " involves:@me"
        } else if query.count + repositories.count + text.count + 2 <= InboxScope.maxQueryLength {
            query += " " + repositories
        } else {
            query += " " + owners
        }
        if !text.isEmpty { query += " \(text)" }
        for author in excludedAuthors {
            let qualifier = " -author:\(author)"
            guard query.count + qualifier.count <= InboxScope.maxQueryLength else { break }
            query += qualifier
        }
        return query
    }
}

/// A pull request named in a search text.
public enum PullRequestReference: Equatable, Sendable {
    /// `1234` or `#1234`: the number in the repositories searched.
    case number(Int)
    /// `owner/repo#1234` or a pull request link: that pull request, in whichever repository.
    case pullRequest(PullRequestID)

    public init?(_ text: String) {
        var text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.hasPrefix("<"), text.hasSuffix(">") { text = String(text.dropFirst().dropLast()) }
        let digits = text.hasPrefix("#") ? String(text.dropFirst()) : text
        if !digits.isEmpty, digits.allSatisfy(\.isASCII), let number = Int(digits), number > 0 {
            self = .number(number)
        } else if let id = PullRequestID(text), id.number > 0 {
            self = .pullRequest(id)
        } else if let id = Self.pullRequest(link: text) {
            self = .pullRequest(id)
        } else {
            return nil
        }
    }

    /// The text names pull requests: a number, `owner/repo#1234`, or links to pull requests anywhere in it.
    public static func names(_ text: String) -> Bool {
        Self(text) != nil || !links(in: text).isEmpty
    }

    /// The pull requests linked anywhere in a text, e.g. a chat message pasted as a whole ("can you review
    /// https://github.com/…/pull/12?"), in order and without repeats.
    public static func links(in text: String) -> [PullRequestID] {
        guard let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue) else {
            return []
        }
        let range = NSRange(text.startIndex..., in: text)
        var ids: [PullRequestID] = []
        for match in detector.matches(in: text, range: range) {
            guard let url = match.url, let id = pullRequest(url: url), !ids.contains(id) else { continue }
            ids.append(id)
        }
        return ids
    }

    /// `https://github.com/owner/repo/pull/1234` (with or without a tab such as `/files`; any host, so GitHub
    /// Enterprise links work too).
    private static func pullRequest(link: String) -> PullRequestID? {
        URL(string: link).flatMap { pullRequest(url: $0) }
    }

    /// A pull request link, also wrapped by Microsoft Defender's Safe Links (Teams, Outlook): the real link is
    /// its `url` parameter.
    private static func pullRequest(url: URL) -> PullRequestID? {
        guard url.scheme == "https" || url.scheme == "http" else { return nil }
        if url.host()?.contains("safelinks") == true,
            let wrapped = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?
                .first(where: { $0.name == "url" })?.value.flatMap(URL.init(string:)),
            wrapped.host()?.contains("safelinks") != true
        {
            return pullRequest(url: wrapped)
        }
        let parts = url.pathComponents.filter { $0 != "/" }
        guard parts.count >= 4, parts[2] == "pull", let number = Int(parts[3]), number > 0 else { return nil }
        return PullRequestID(owner: parts[0], repository: parts[1], number: number)
    }
}
