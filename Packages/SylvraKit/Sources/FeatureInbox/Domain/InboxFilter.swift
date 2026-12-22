import Foundation
import SylvraCore

/// A pull request hidden by hand, with its title for the list of hidden ones.
public struct HiddenPullRequest: Equatable, Sendable, Codable, Identifiable {
    /// `owner/repository#number`.
    public let id: String
    public let title: String

    public init(id: PullRequestID, title: String) {
        self.id = id.description
        self.title = title
    }
}

/// Persistent filter preferences of the pull request lists (kept on this Mac only).
public struct InboxFilterPreferences: Equatable, Sendable, Codable {
    /// Hide pull requests by bot accounts (Renovate, Dependabot …).
    public var hidesBots = false
    /// Hide drafts of other people; the user's own drafts always stay visible.
    public var hidesOthersDrafts = false
    /// Logins whose pull requests are hidden (lowercased, sorted).
    public private(set) var hiddenAuthors: [String] = []
    /// Single pull requests hidden by hand, the user's own too (e.g. private ones on the office Mac).
    public private(set) var hiddenPullRequests: [HiddenPullRequest] = []

    public init(
        hidesBots: Bool = false, hidesOthersDrafts: Bool = false, hiddenAuthors: [String] = [],
        hiddenPullRequests: [HiddenPullRequest] = []
    ) {
        self.hidesBots = hidesBots
        self.hidesOthersDrafts = hidesOthersDrafts
        self.hiddenAuthors = Array(Set(hiddenAuthors.map { $0.lowercased() })).sorted()
        self.hiddenPullRequests = hiddenPullRequests
    }

    enum CodingKeys: String, CodingKey {
        case hidesBots, hidesOthersDrafts, hiddenAuthors, hiddenPullRequests
    }

    /// Preferences saved by an earlier version lack the newer fields.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            hidesBots: try container.decodeIfPresent(Bool.self, forKey: .hidesBots) ?? false,
            hidesOthersDrafts: try container.decodeIfPresent(Bool.self, forKey: .hidesOthersDrafts) ?? false,
            hiddenAuthors: try container.decodeIfPresent([String].self, forKey: .hiddenAuthors) ?? [],
            hiddenPullRequests: try container.decodeIfPresent([HiddenPullRequest].self, forKey: .hiddenPullRequests)
                ?? [])
    }

    public mutating func hideAuthor(_ login: String) {
        self = InboxFilterPreferences(
            hidesBots: hidesBots, hidesOthersDrafts: hidesOthersDrafts, hiddenAuthors: hiddenAuthors + [login],
            hiddenPullRequests: hiddenPullRequests)
    }

    public mutating func showAuthor(_ login: String) {
        hiddenAuthors.removeAll { $0 == login.lowercased() }
    }

    public mutating func hide(_ id: PullRequestID, title: String) {
        guard !isHidden(id) else { return }
        hiddenPullRequests.append(HiddenPullRequest(id: id, title: title))
    }

    public mutating func show(_ hidden: HiddenPullRequest) {
        hiddenPullRequests.removeAll { $0.id == hidden.id }
    }

    public func isHidden(_ id: PullRequestID) -> Bool {
        hiddenPullRequests.contains { $0.id == id.description }
    }

    /// Number of active preferences (for the filter button badge).
    public var activeCount: Int {
        (hidesBots ? 1 : 0) + (hidesOthersDrafts ? 1 : 0) + hiddenAuthors.count + hiddenPullRequests.count
    }
}

/// Quick filters shown as chips above the list (not persisted).
public enum QuickFilter: String, CaseIterable, Identifiable, Sendable {
    /// Still waiting for an approving review.
    case needsReview
    /// CI failed.
    case ciFailing
    /// Up to size M (< 400 changed lines).
    case small

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .needsReview: String(localized: "Needs review")
        case .ciFailing: String(localized: "CI failing")
        case .small: String(localized: "Small")
        }
    }

    public var systemImage: String {
        switch self {
        case .needsReview: "eye"
        case .ciFailing: "xmark.octagon"
        case .small: "s.circle"
        }
    }

    func matches(_ pullRequest: PullRequestSummary) -> Bool {
        switch self {
        case .needsReview: pullRequest.reviewDecision == .reviewRequired
        case .ciFailing: pullRequest.checkState == .failure
        case .small: [.xs, .s, .m].contains(pullRequest.size)
        }
    }
}

/// Everything that decides whether a pull request is listed.
public struct PullRequestFilter: Equatable, Sendable {
    public var preferences = InboxFilterPreferences()
    public var quickFilters: Set<QuickFilter> = []
    /// Only pull requests of this author (login).
    public var author: String?
    /// Open (the default), closed and merged, or all: searched on GitHub, not filtered here.
    public var state: PullRequestStateFilter = .open
    /// The signed-in user, whose drafts are never hidden.
    public var viewerLogin: String?
    /// For a moment, list what the persistent preferences hide (dimmed), to show some of it again.
    public var revealsHidden = false

    public init(
        preferences: InboxFilterPreferences = InboxFilterPreferences(), quickFilters: Set<QuickFilter> = [],
        author: String? = nil, viewerLogin: String? = nil
    ) {
        self.preferences = preferences
        self.quickFilters = quickFilters
        self.author = author
        self.viewerLogin = viewerLogin
    }

    /// Quick filters or an author are selected (cleared with one click).
    public var hasTemporaryFilters: Bool {
        !quickFilters.isEmpty || author != nil || state != .open || revealsHidden
    }

    public func matches(_ pullRequest: PullRequestSummary) -> Bool {
        if let author, author.lowercased() != pullRequest.author.login.lowercased() { return false }
        if !revealsHidden, hidesByPreference(pullRequest) { return false }
        return quickFilters.allSatisfy { $0.matches(pullRequest) }
    }

    /// The persistent preferences hide it (hidden by hand, its author hidden, a bot, someone else's draft).
    public func hidesByPreference(_ pullRequest: PullRequestSummary) -> Bool {
        let login = pullRequest.author.login.lowercased()
        let isMine = viewerLogin.map { $0.lowercased() == login } ?? false
        if preferences.isHidden(pullRequest.id) { return true }
        if preferences.hiddenAuthors.contains(login), !isMine { return true }
        if preferences.hidesBots, pullRequest.isByBot { return true }
        return preferences.hidesOthersDrafts && pullRequest.isDraft && !isMine
    }
}
