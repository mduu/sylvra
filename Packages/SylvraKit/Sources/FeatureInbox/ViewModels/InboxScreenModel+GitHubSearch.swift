import Foundation
import SylvraCore

/// Pull requests searched on GitHub: the browsed repository's, and from the inbox closed and merged ones of the
/// inbox repositories, or ones a number or link names, whatever their state.
extension InboxScreenModel {
    /// The browsed repository's pull requests in groups: waiting for you, yours, all others. Pull requests on the
    /// to-do list are listed there only. Closed ones are one group: waiting and review requests are over.
    public var browserGroups: [(title: String, pullRequests: [PullRequestSummary])] {
        guard let browser else { return [] }
        if browser.query.state != .open {
            let visible = browser.pullRequests.filter { !todos.contains($0.id) && activeFilter.matches($0) }
            return visible.isEmpty ? [] : [(title: browser.query.state.title, pullRequests: visible)]
        }
        let waiting = Set(
            (snapshot.pullRequests(in: .requestedFromMe) + snapshot.pullRequests(in: .myTeams)).map(\.id))
        let viewer = snapshot.viewerLogin?.lowercased()
        let visible = browser.pullRequests.filter { !todos.contains($0.id) && activeFilter.matches($0) }
        let requested = Set(snapshot.pullRequests(in: .requestedFromMe).map(\.id))
        let isDone = { (pullRequest: PullRequestSummary) in
            pullRequest.isWaitingOnOthers && !requested.contains(pullRequest.id)
        }
        let open = visible.filter { !isDone($0) && $0.author.login.lowercased() != viewer }
        let groups: [(String, [PullRequestSummary])] = [
            (String(localized: "Waiting for you"), open.filter { waiting.contains($0.id) }),
            (String(localized: "Yours"), visible.filter { $0.author.login.lowercased() == viewer }),
            (String(localized: "Open"), open.filter { !waiting.contains($0.id) }),
            (String(localized: "Waiting on others"), visible.filter(isDone)),
        ]
        return groups.filter { !$0.1.isEmpty }.map { (title: $0.0, pullRequests: $0.1) }
    }

    /// The browsed repository's pull requests closed or merged in the last 7 days, filtered like the list (shown
    /// only with the open ones and no search).
    public var browserRecentlyClosedPullRequests: [PullRequestSummary] {
        guard let browser, browser.query.state == .open, browser.query.text.isEmpty,
            let recent = browserRecentlyClosed
        else { return [] }
        return recent.pullRequests.filter { !todos.contains($0.id) && activeFilter.matches($0) }
    }

    /// Loads the browsed repository's recently closed pull requests (first page).
    public func loadBrowserRecentlyClosed() async {
        await browserRecentlyClosed?.load(
            matching: InboxSection.recentlyClosedQualifier(), state: .closed,
            excludingAuthors: filter.preferences.hiddenAuthors)
    }

    /// How the inbox (not a browsed repository) uses the search on GitHub.
    public enum GitHubSearchMode: Equatable, Sendable {
        /// Closed and merged (or all) pull requests replace the inbox sections.
        case replacesSections
        /// Below the sections: the pull requests a number or link names, whatever their state.
        case namedPullRequests
    }

    public var gitHubSearchMode: GitHubSearchMode? {
        guard browser == nil, gitHubSearch != nil else { return nil }
        if filter.state != .open { return .replacesSections }
        return PullRequestReference.names(searchText) ? .namedPullRequests : nil
    }

    /// The pull requests found on GitHub, as listed: filtered, and without those on the to-do list or (below the
    /// sections) already listed there.
    public var gitHubSearchResults: [PullRequestSummary] {
        guard let mode = gitHubSearchMode, let gitHubSearch else { return [] }
        let listed =
            mode == .namedPullRequests
            ? Set(visibleSections.flatMap(\.pullRequests).map(\.id)) : []
        return gitHubSearch.pullRequests.filter {
            !todos.contains($0.id) && !listed.contains($0.id)
                && (mode == .namedPullRequests || activeFilter.matches($0))
        }
    }

    /// Pull requests the filters hide in the list shown (the hint below the filters).
    public var shownHiddenCount: Int {
        if browser != nil { return browserHiddenCount }
        if gitHubSearchMode == .replacesSections {
            return gitHubSearch.map { $0.pullRequests.filter { !activeFilter.matches($0) }.count } ?? 0
        }
        return hiddenCount
    }

    /// What the search on GitHub depends on: it loads again when this changes (`nil`: no search on GitHub).
    public struct GitHubSearchKey: Equatable, Sendable {
        let repositories: [InboxRepository]
        let text: String
        let state: PullRequestStateFilter
        let excludedAuthors: [String]
    }

    public var gitHubSearchKey: GitHubSearchKey? {
        guard let mode = gitHubSearchMode, let gitHubSearch else { return nil }
        return GitHubSearchKey(
            repositories: gitHubSearch.repositories, text: searchText.trimmingCharacters(in: .whitespaces),
            state: mode == .replacesSections ? filter.state : .all, excludedAuthors: filter.preferences.hiddenAuthors)
    }

    /// Searches on GitHub for the current key; typing is debounced (the caller's task is cancelled when the key
    /// changes).
    public func searchOnGitHub(debounce: Duration = .milliseconds(350)) async {
        guard let key = gitHubSearchKey, let gitHubSearch else { return }
        if !key.text.isEmpty {
            try? await Task.sleep(for: debounce)
            guard !Task.isCancelled else { return }
        }
        await gitHubSearch.load(matching: key.text, state: key.state, excludingAuthors: key.excludedAuthors)
    }

    public func setState(_ state: PullRequestStateFilter) {
        filter.state = state
    }
}
